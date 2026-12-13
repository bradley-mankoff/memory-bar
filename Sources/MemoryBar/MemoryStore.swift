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
    /// second Watched interval. It stays set while a read is in flight,
    /// so the next tick after it lands still reads fresh.
    private var popupOpenedAwaitingRead = false
    /// When the process list was last read, the start of that read. The
    /// tick decision measures the Watched interval from here.
    private var lastProcessReadAt: Date?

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

    /// One three second tick. The totals and Total CPU Used are read on
    /// every tick, so the Bar label stays live as today. Whether the tick
    /// also reads the whole process list is MemoryCore's decision, made
    /// from the popup state, the Wanted file's modification time, the last
    /// process read, the newest Memory Use Sample and the `top` sample
    /// age; this store holds none of those rules. The process read runs
    /// off the main thread because a fresh `top` sample costs about half
    /// a second; the totals and CPU ticks are cheap enough to read on the
    /// spot. Refresh passes `forceTopSample`, which reads the process
    /// list and a fresh `top` sample without waiting for the decision.
    func refresh(forceTopSample: Bool = false) {
        snapshot.totals = LiveTotals.read()
        if let ticks = LiveCPU.read() {
            snapshot.totalCPUUsed = cpuSampler.sample(ticks)
        }
        guard !isRefreshInFlight else { return }
        let now = Date()
        let decision = MemoryCore.decision(
            at: now,
            popupIsOpen: popupIsOpen,
            popupOpened: popupOpenedAwaitingRead,
            wantedModifiedAt: WantedFile.modificationTime(at: WantedFile.defaultURL),
            lastProcessReadAt: lastProcessReadAt,
            newestMemoryUseSampleAt: memoryUseRecord.newestMemoryUseSampleTime,
            topSampleAge: topCache.age(at: now)
        )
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
