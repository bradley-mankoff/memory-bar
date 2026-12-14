import Foundation

/// The per-refresh decision MemoryStore asks for: whether this refresh
/// reads the whole process list, and how old a `top` sample it may reuse
/// while doing so. When a refresh happens — and whether memory-bar is
/// Watched at that moment — is bar-kit's RefreshSchedule's affair now, so
/// a caller passes those facts in (Watched from bar-kit's SnapshotFile,
/// which also reads the Wanted file) and gets this answer back. Every
/// refresh reads the totals and Total CPU Used; this decision is only
/// about the process list.
public enum MemoryCore {
    /// While not Watched a `top` sample may be reused for up to ten
    /// minutes, so the once-a-minute Memory Use Sample does not run `top`
    /// every minute. The roughly 280 processes only `top` can measure are
    /// system ones whose sizes move slowly; the person's own processes are
    /// measured exactly either way.
    public static let topMaximumAgeWhileNotWatched: TimeInterval = 10 * 60

    /// Whether this refresh reads the process list, and how old a `top`
    /// sample may be reused on this refresh.
    public struct Decision: Equatable, Sendable {
        public var readsProcesses: Bool
        public var topMaximumAge: TimeInterval

        public init(
            readsProcesses: Bool,
            topMaximumAge: TimeInterval
        ) {
            self.readsProcesses = readsProcesses
            self.topMaximumAge = topMaximumAge
        }
    }

    /// The decision for one refresh. The refresh reads the process list
    /// when memory-bar is Watched, when it is the first refresh since
    /// launch, or when a Memory Use Sample is due: none stored yet, or the
    /// newest one at least a sample interval old. Otherwise the refresh
    /// keeps the last process list and its read time in the Bar Snapshot.
    public static func decision(
        at now: Date,
        isWatched: Bool,
        isFirstRefresh: Bool,
        newestMemoryUseSampleAt: Date?
    ) -> Decision {
        let sampleDue = isDue(since: newestMemoryUseSampleAt, every: MemoryUseRecord.sampleInterval, at: now)
        // While Watched the limit is the cache's own, so the two cannot
        // drift apart; while not Watched the ten minute limit above holds.
        let topMaximumAge = isWatched
            ? TopFootprintCache.maximumAge
            : topMaximumAgeWhileNotWatched
        return Decision(
            readsProcesses: isWatched || isFirstRefresh || sampleDue,
            topMaximumAge: topMaximumAge
        )
    }

    /// Whether a read is due: true when it has never happened (`last` is
    /// nil), or when at least `interval` has passed since it last happened.
    private static func isDue(since last: Date?, every interval: TimeInterval, at now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= interval
    }
}
