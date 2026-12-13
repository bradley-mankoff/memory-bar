import AppKit
import Foundation
import SwiftUI
import MemoryCore

@MainActor
final class MemoryStore: ObservableObject {
    @Published private(set) var snapshot = MemorySnapshot(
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

    private var timer: Timer?
    private let refreshInterval: TimeInterval = 3
    private var cpuSampler = CPUUsageSampler()
    private var topCache = TopFootprintCache()
    private var isRefreshInFlight = false
    /// The rolling day of memory use, loaded so the window outlives a restart.
    private var memoryUseRecord = MemoryUseRecordFile.load(from: MemoryUseRecordFile.defaultURL)
    /// Whether the popup is shown, told by its appearance in ContentView.
    private var popupIsOpen = false
    /// True from the popup opening until a process read has started for
    /// that opening, so that tick reads at once even inside the fifteen
    /// second Watched interval. `popupDidOpen` sets it and calls
    /// `refresh()` itself, and the read that starts there clears it as
    /// that read starts. It is left set only when a read already in
    /// flight makes `refresh()` return early before a new read starts,
    /// so the next tick reads instead of waiting out the interval.
    private var popupOpenedAwaitingRead = false
    /// When the process list was last read, the start of that read. The
    /// tick decision measures the Watched interval from here.
    private var lastProcessReadAt: Date?
    /// When the totals were last read. The tick decision measures the
    /// totals and Bar label intervals from here.
    private var lastTotalsReadAt: Date?
    /// The Bar label text and colour currently shown, so a refresh whose
    /// label is unchanged publishes no new image.
    private var displayedBarLabel = DisplayedBarLabel()

    init() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    var barLabel: String {
        BarLabel.text(used: snapshot.totals.memoryUsed, totalCPUUsed: snapshot.totalCPUUsed)
    }

    var barColor: MemoryColor {
        MemoryColor(
            forUsedMemory: snapshot.totals.memoryUsed,
            physicalMemory: snapshot.totals.physicalMemory
        )
    }

    /// The ranked rows narrowed by the Search field. The rows arrive already
    /// largest first, so a keystroke only filters them and never re-sorts.
    var visibleProcesses: [MemoryProcess] {
        ProcessList.filtered(snapshot.processes, search: searchText)
    }

    /// The popup opened: the rows it already holds stay on screen at once,
    /// and this asks for a fresh read now rather than at the next timer
    /// tick, so fresh sizes follow within about a second.
    func popupDidOpen() {
        popupIsOpen = true
        popupOpenedAwaitingRead = true
        refresh()
    }

    /// The popup closed: the popup half of Watched ends on the next tick.
    func popupDidClose() {
        popupIsOpen = false
        popupOpenedAwaitingRead = false
    }

    /// One timer tick (every three seconds, so the popup opening and the
    /// Wanted file's renewal are noticed promptly). MemoryCore's decision
    /// says whether this tick reads the totals, Total CPU Used and the
    /// Bar label — every fifteen seconds while Watched, every sixty
    /// otherwise, at once on the tick the popup opens — and whether it
    /// also reads the whole process list; the rules are MemoryCore's, and
    /// this store only tracks the facts it passes in (the popup state,
    /// the flag that the popup opened awaiting a read, and the times of
    /// the last reads), plus the Wanted file's modification time and the
    /// newest Memory Use Sample time, which the Wanted file and the
    /// record hold. A tick that is not due for the totals reads only the
    /// Wanted file's modification time. Total CPU Used is therefore the
    /// average since the previous totals refresh. The process read runs
    /// off the main thread because a fresh `top` sample costs about half
    /// a second; the totals and CPU ticks are cheap enough to read on the
    /// spot. Refresh passes `forceTopSample`, which reads the totals and
    /// the process list with a fresh `top` sample without waiting for the
    /// decision.
    func refresh(forceTopSample: Bool = false) {
        let now = Date()
        let decision = MemoryCore.decision(
            at: now,
            popupIsOpen: popupIsOpen,
            popupOpened: popupOpenedAwaitingRead,
            wantedModifiedAt: WantedFile.modificationTime(at: WantedFile.defaultURL),
            lastProcessReadAt: lastProcessReadAt,
            lastTotalsReadAt: lastTotalsReadAt,
            newestMemoryUseSampleAt: memoryUseRecord.newestMemoryUseSampleTime
        )
        if forceTopSample || decision.readsTotals {
            snapshot.totals = LiveTotals.read()
            if let ticks = LiveCPU.read() {
                snapshot.totalCPUUsed = cpuSampler.sample(ticks)
            }
            lastTotalsReadAt = now
            publishBarLabelImageIfChanged()
        }
        guard !isRefreshInFlight else { return }
        guard forceTopSample || decision.readsProcesses else { return }
        popupOpenedAwaitingRead = false
        lastProcessReadAt = now
        isRefreshInFlight = true
        let cached = topCache
        let force = forceTopSample
        let maximumAge = decision.topMaximumAge
        Task { @MainActor in
            let reading = await Self.read(cache: cached, at: now, force: force, maximumAge: maximumAge)
            self.topCache = reading.cache
            self.snapshot.processes = reading.rows
            self.sizesAreApproximate = reading.top.isApproximate
            self.hasReadProcesses = true
            self.lastUpdated = Date()
            self.isRefreshInFlight = false
            self.recordMemoryUse(at: now)
        }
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
    /// main thread.
    private func recordMemoryUse(at time: Date) {
        guard memoryUseRecord.record(
            at: time,
            totals: snapshot.totals,
            processes: snapshot.processes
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
