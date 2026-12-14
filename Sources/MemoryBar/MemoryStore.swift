import AppKit
import BarSnapshot
import Foundation
import SwiftUI
import MemoryCore

/// The two readings bar-kit's RefreshSchedule polls while it waits — whether
/// the popup is open and whether the displays sleep. The schedule polls them
/// from whatever thread its wait runs on, while the popup and the workspace
/// notices report them from the main thread, so they sit behind a lock
/// rather than on the main actor: a reading taken off the main actor must
/// never race the main thread's writes.
private final class RefreshSignals: @unchecked Sendable {
    private let lock = NSLock()
    private var popupOpen = false
    private var displaysAsleep = false

    var isPopupOpen: Bool { withLock { popupOpen } }

    var areDisplaysAsleep: Bool { withLock { displaysAsleep } }

    func setPopupOpen(_ isOpen: Bool) {
        withLock { popupOpen = isOpen }
    }

    func setDisplaysAsleep(_ isAsleep: Bool) {
        withLock { displaysAsleep = isAsleep }
    }

    private func withLock<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}

@MainActor
final class MemoryStore: ObservableObject {
    /// The Source bar-kit names this Bar by, for its schedule and its
    /// Wanted file.
    private static let source = "memory-bar"

    @Published private(set) var reading = MemoryReading(
        totals: LiveTotals.read(),
        totalCPUUsed: 0,
        processes: []
    )
    @Published var searchText = ""
    @Published private(set) var lastUpdated = Date()
    /// True once the first live reading has replaced the empty sample rows.
    @Published private(set) var hasReadProcesses = false
    @Published private(set) var sizesAreApproximate = false
    /// The Bar label image the menu bar shows. Replaced only when the
    /// label's text or colour changes, because macOS redraws the menu bar
    /// item once per display when its image changes.
    @Published private(set) var barLabelImage = NSImage()

    private var cpuSampler = CPUUsageSampler()
    private var topCache = TopFootprintCache()
    private var isRefreshInFlight = false
    /// The rolling day of memory use, loaded so the window outlives a restart.
    private var memoryUseRecord = MemoryUseRecordFile.load(from: MemoryUseRecordFile.defaultURL)
    /// When the process list was last read, the start of that read. A refresh
    /// that does not read the process list keeps this time in its Bar
    /// Snapshot beside the last list.
    private var lastProcessReadAt: Date?
    /// Whether any refresh has run since launch. The first one reads the
    /// process list even when a fresh Memory Use Sample from before the
    /// relaunch would otherwise excuse it, because no list is in hand yet.
    private var hasRefreshed = false
    /// The Bar label text and colour currently shown, so a refresh whose
    /// label is unchanged publishes no new image.
    private var displayedBarLabel = DisplayedBarLabel()
    /// The Snapshot file the app replaces whole after every refresh, and
    /// the Wanted file it reads to decide whether memory-bar is Watched.
    private let snapshotFile = SnapshotFile()
    /// The popup-open and displays-asleep readings the schedule polls.
    private let signals = RefreshSignals()
    /// The workspace notices this store watches, kept so they can be
    /// removed when the store goes.
    private var watching: [NSObjectProtocol] = []
    /// The schedule's run, cancelled when the store goes.
    private var scheduleTask: Task<Void, Never>?

    init() {
        let signals = self.signals
        // The displays-asleep reading comes from the workspace's screen
        // sleep and wake notices: nobody can see the menu bar while the
        // displays sleep, and bar-kit's schedule refreshes not at all then,
        // so no Memory Use Sample is stored during a sleep either.
        let centre = NSWorkspace.shared.notificationCenter
        watching.append(centre.addObserver(
            forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main
        ) { [signals] _ in
            signals.setDisplaysAsleep(true)
        })
        watching.append(centre.addObserver(
            forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main
        ) { [signals] _ in
            signals.setDisplaysAsleep(false)
        })

        // memory-bar refreshes on bar-kit's shared schedule instead of its
        // own timer: every 15 seconds while Watched, every 60 seconds
        // otherwise, at once when someone starts looking, and not at all
        // while the displays sleep. The schedule reads Watched itself
        // from the popup-open signal below and the Wanted file through
        // SnapshotFile, so memory-bar keeps no reader of that file.
        let schedule = RefreshSchedule(
            source: Self.source,
            snapshotFile: snapshotFile,
            popupOpen: { signals.isPopupOpen },
            displaysAsleep: { signals.areDisplaysAsleep }
        )
        scheduleTask = Task { [weak self] in
            try? await schedule.run { [weak self] in
                await self?.refresh()
            }
        }
    }

    deinit {
        scheduleTask?.cancel()
        for token in watching {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
        }
    }

    var barLabel: String {
        BarLabel.text(used: reading.totals.memoryUsed, totalCPUUsed: reading.totalCPUUsed)
    }

    var barColor: MemoryColor {
        MemoryColor(
            forUsedMemory: reading.totals.memoryUsed,
            physicalMemory: reading.totals.physicalMemory
        )
    }

    /// The ranked rows narrowed by the Search field. The rows arrive already
    /// largest first, so a keystroke only filters them and never re-sorts.
    var visibleProcesses: [MemoryProcess] {
        ProcessList.filtered(reading.processes, search: searchText)
    }

    /// The popup opened: the rows it already holds stay on screen at once.
    /// No read starts here, because the schedule notices the popup-open
    /// signal within a second and refreshes at once when Looking starts.
    func popupDidOpen() {
        signals.setPopupOpen(true)
    }

    /// The popup closed: the popup half of Watched ends, and the schedule
    /// returns to its sixty-second wait at the next refresh.
    func popupDidClose() {
        signals.setPopupOpen(false)
    }

    /// One refresh, on bar-kit's schedule or from the popup's Refresh
    /// button. Every refresh reads the totals and Total CPU Used, which
    /// are cheap. MemoryCore's decision says whether this refresh also
    /// reads the whole process list — while Watched, when a Memory Use
    /// Sample is due, or on the first refresh since launch — and the
    /// Refresh button passes `forceTopSample`, which reads the process
    /// list with a fresh `top` sample without waiting for the decision.
    /// A refresh that does not read the process list keeps the last list
    /// and its read time in the Bar Snapshot it saves. The process read
    /// runs off the main thread because a fresh `top` sample costs about
    /// half a second. After the reading is in hand, the Bar Snapshot is
    /// built by MemoryCore's builder and saved whole to the Snapshot file
    /// for the status page.
    func refresh(forceTopSample: Bool = false) async {
        guard !isRefreshInFlight else { return }
        isRefreshInFlight = true
        defer { isRefreshInFlight = false }

        let now = Date()
        let isWatched = snapshotFile.isLooking(
            source: Self.source,
            popupOpen: signals.isPopupOpen,
            now: now
        )
        let decision = MemoryCore.decision(
            at: now,
            isWatched: isWatched,
            isFirstRefresh: !hasRefreshed,
            newestMemoryUseSampleAt: memoryUseRecord.newestMemoryUseSampleTime
        )
        hasRefreshed = true

        reading.totals = LiveTotals.read()
        if let ticks = LiveCPU.read() {
            reading.totalCPUUsed = cpuSampler.sample(ticks)
        }
        publishBarLabelImageIfChanged()

        if forceTopSample || decision.readsProcesses {
            lastProcessReadAt = now
            let cached = topCache
            let result = await Self.read(
                cache: cached,
                at: now,
                force: forceTopSample,
                maximumAge: decision.topMaximumAge
            )
            topCache = result.cache
            reading.processes = result.rows
            sizesAreApproximate = result.top.isApproximate
            hasReadProcesses = true
            lastUpdated = Date()
            recordMemoryUse(at: now)
        }

        let snapshot = BarSnapshotBuilder.make(
            reading: reading,
            sizesAreApproximate: sizesAreApproximate,
            processesReadAt: lastProcessReadAt,
            generatedAt: Date(),
            refreshSeconds: Int(
                isWatched
                    ? RefreshSchedule.intervalWhileLooking
                    : RefreshSchedule.intervalWhileNotLooking
            )
        )
        let snapshotFile = self.snapshotFile
        await Task.detached(priority: .utility) {
            try? snapshotFile.write(snapshot)
        }.value
    }

    /// Publishes a new Bar label image only when the label's text or
    /// colour differs from the one shown, so an unchanged label leaves the
    /// menu bar item undrawn.
    private func publishBarLabelImageIfChanged() {
        let text = barLabel
        let color = barColor
        if displayedBarLabel.update(text: text, color: color) {
            barLabelImage = BarLabelImage.make(text: text, color: color)
        }
    }

    /// Stores one sample of the totals and the top processes when the record is
    /// due, which its one-a-minute interval decides. The sample reuses the rows
    /// this refresh already read, so recording adds no subprocess and no second
    /// process-table read; only the once-a-minute whole-file write leaves the
    /// main thread. No refresh runs while the displays sleep, so no sample
    /// is stored then; a Memory Drop across a sleep shows as one drop
    /// between the samples on either side.
    private func recordMemoryUse(at time: Date) {
        guard memoryUseRecord.record(
            at: time,
            totals: reading.totals,
            processes: reading.processes
        ) else { return }
        let record = memoryUseRecord
        let url = MemoryUseRecordFile.defaultURL
        Task.detached(priority: .utility) {
            try? MemoryUseRecordFile.save(record, to: url)
        }
    }

    /// Reads the process table on a background thread. Only Sendable values
    /// cross the boundary, so no view state is touched off the main actor.
    nonisolated private static func read(
        cache: TopFootprintCache,
        at now: Date,
        force: Bool,
        maximumAge: TimeInterval
    ) async -> (cache: TopFootprintCache, top: TopMemorySample, rows: [MemoryProcess]) {
        await Task.detached(priority: .utility) {
            var cache = cache
            let top = cache.sample(at: now, force: force, maximumAge: maximumAge) { LiveProcesses.topSample() }
            let rows = ProcessList.rows(from: LiveProcesses.readings(topSample: top))
            return (cache, top, rows)
        }.value
    }
}
