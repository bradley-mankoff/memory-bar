import AppKit
import BarKitUI
import BarSnapshot
import Combine
import Foundation
import MemoryCore

/// The two readings bar-kit's RefreshSchedule polls while it waits — whether
/// the popup is open and whether the displays sleep. The schedule polls them
/// from whatever thread its wait runs on, while the popup and the workspace
/// notices report them from the main thread, so they sit behind a lock
/// rather than on the main actor: a reading taken off the main actor must
/// never race the main thread's writes. The popup-open reading is filled on
/// the main thread from bar-kit's `BarSnapshotModel` (see the sink in
/// `MemoryStore.init`): the model is not Sendable, so the schedule must
/// never read it directly off the main thread.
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

/// Not an `ObservableObject`: nothing publishes from the store any
/// more — bar-kit's model is the published value the views observe —
/// so conforming would be a shell with no publisher behind it.
@MainActor
final class MemoryStore {
    /// The Source bar-kit names this Bar by, for its schedule and its
    /// Wanted file.
    private static let source = "memory-bar"

    /// The latest reading, kept only to build the next Bar Snapshot.
    /// Nothing in the UI reads it any more — bar-kit draws from the model —
    /// so it is a plain private var: publishing it would re-run the App's
    /// Scene body on every refresh for no reader.
    private var reading: MemoryReading

    /// The one model bar-kit draws the Bar label and the popup from:
    /// created with the first Bar Snapshot taken at launch, so the menu
    /// bar is never blank, and handed each new Bar Snapshot after every
    /// refresh — the same value saved to the Snapshot file, so the menu
    /// and the status page show the same text. The model also owns the
    /// popup's Search field text and filtering. Its published `isPopupOpen` is
    /// mirrored into the refresh signals on the main thread (see `init`),
    /// so the schedule's popup-open reading comes from the model without
    /// the schedule ever touching the non-Sendable model off that thread.
    let snapshotModel: BarSnapshotModel

    private var cpuSampler = CPUUsageSampler()
    private var topCache = TopFootprintCache()
    private var isRefreshInFlight = false
    /// The rolling day of memory use, loaded so the window outlives a restart.
    private var memoryUseRecord = MemoryUseRecordFile.load(from: MemoryUseRecordFile.defaultURL)
    /// When the process list was last read, the start of that read. A refresh
    /// that does not read the process list keeps this time in its Bar
    /// Snapshot beside the last list.
    private var lastProcessReadAt: Date?
    /// Whether some sizes in the last list read came from `top`, which the
    /// Bar Snapshot says with its "Sizes approximate" note. Kept between
    /// refreshes for the refreshes that do not read a fresh list.
    private var sizesAreApproximate = false
    /// Whether any refresh has run since launch. The first one reads the
    /// process list even when a fresh Memory Use Sample from before the
    /// relaunch would otherwise excuse it, because no list is in hand yet.
    private var hasRefreshed = false
    /// The Snapshot file the app replaces whole after every refresh, and
    /// the Wanted file it reads to decide whether memory-bar is Watched.
    private let snapshotFile = SnapshotFile()
    /// The popup-open and displays-asleep readings the schedule polls.
    private let signals = RefreshSignals()
    /// The subscription mirroring the model's `isPopupOpen` into the
    /// signals, kept so the mirror lives as long as the store.
    private var popupOpenSubscription: AnyCancellable?
    /// The workspace notices this store watches, kept so they can be
    /// removed when the store goes.
    private var watching: [NSObjectProtocol] = []
    /// The schedule's run, cancelled when the store goes.
    private var scheduleTask: Task<Void, Never>?

    init() {
        // The first Bar Snapshot, taken at launch from the opening
        // reading, so the Bar label bar-kit draws is never blank while
        // the first refresh reads the process list. Its sampler is a
        // throwaway copy, not kept as `cpuSampler`: keeping it would
        // make the first scheduled refresh measure Total CPU Used over
        // the milliseconds since launch, quantised to 10 ms ticks,
        // instead of the average since boot the fresh sampler reports.
        var sampler = CPUUsageSampler()
        let initialReading = MemoryReading(
            totals: LiveTotals.read(),
            totalCPUUsed: Self.totalCPUUsed(using: &sampler),
            processes: []
        )
        reading = initialReading
        let firstSnapshot = BarSnapshotBuilder.make(
            reading: initialReading,
            sizesAreApproximate: false,
            processesReadAt: nil,
            generatedAt: Date(),
            refreshSeconds: Int(RefreshSchedule.intervalWhileNotLooking)
        )
        snapshotModel = BarSnapshotModel(snapshot: firstSnapshot)

        let signals = self.signals
        // Fill the schedule's popup-open reading from the model, on the
        // main thread where the popup view publishes `isPopupOpen`. The
        // lock-guarded mirror is what the schedule polls off the main
        // thread; the model itself is never read there.
        popupOpenSubscription = snapshotModel.$isPopupOpen.sink { [signals] isOpen in
            signals.setPopupOpen(isOpen)
        }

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
        // from the popup-open reading mirrored from the model and the
        // Wanted file through SnapshotFile, so memory-bar keeps no reader
        // of that file and no popup-open tracking of its own beyond that
        // mirror.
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
    /// built by MemoryCore's builder, handed to bar-kit's model for the
    /// menu bar and popup to draw, and saved whole to the Snapshot file
    /// for the status page: one value, so the menu and the page cannot
    /// differ.
    func refresh(forceTopSample: Bool = false) async {
        guard !isRefreshInFlight else { return }
        isRefreshInFlight = true
        defer { isRefreshInFlight = false }

        let now = Date()
        let isWatched = snapshotFile.isLooking(
            source: Self.source,
            popupOpen: snapshotModel.isPopupOpen,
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
        reading.totalCPUUsed = Self.totalCPUUsed(using: &cpuSampler)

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
        snapshotModel.setSnapshot(snapshot)
        let snapshotFile = self.snapshotFile
        await Task.detached(priority: .utility) {
            try? snapshotFile.write(snapshot)
        }.value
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

    /// Total CPU Used from one tick reading through `sampler`, or the
    /// sampler's last figure when no tick reading is available, so an
    /// opening reading and a refresh sample it the same way.
    private static func totalCPUUsed(using sampler: inout CPUUsageSampler) -> Double {
        guard let ticks = LiveCPU.read() else { return sampler.totalCPUUsed }
        return sampler.sample(ticks)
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
