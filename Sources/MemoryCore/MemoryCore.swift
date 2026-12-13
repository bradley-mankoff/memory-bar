import Foundation

/// The per-tick decision MemoryStore asks for: whether this tick reads the
/// whole process list, and how old a `top` sample it may reuse while doing
/// so. The Bar label and the memory totals are not part of the decision,
/// because they cost about 25 microseconds and stay on every three second
/// tick. A caller passes the facts it holds (the time now from its clock,
/// the popup state from the popup, the Wanted file's modification time from
/// `WantedFile`, and the last read, newest Memory Use Sample and `top`
/// sample age it already tracks) and gets this answer back, so the rules
/// live here rather than in the store.
public enum MemoryCore {
    /// While Watched the process list is read at most this often: the
    /// fifteen second cadence every bar follows while someone is looking.
    public static let watchedProcessReadInterval: TimeInterval = 15

    /// A Wanted file younger than this means someone is looking from the
    /// status page. The status page renews it while its Memory page is
    /// open, and once it stops the file ages out within a minute.
    public static let wantedFreshness: TimeInterval = 60

    /// While not Watched a `top` sample may be reused for up to ten
    /// minutes, so the once-a-minute Memory Use Sample does not run `top`
    /// every minute. The roughly 280 processes only `top` can measure are
    /// system ones whose sizes move slowly; the person's own processes are
    /// measured exactly either way.
    public static let topMaximumAgeWhileNotWatched: TimeInterval = 10 * 60

    /// Whether this tick reads the process list, whether memory_bar is
    /// Watched, how old a `top` sample may be reused on this tick, and
    /// whether the `top` sample the caller holds is young enough to reuse.
    public struct Decision: Equatable, Sendable {
        public var readsProcesses: Bool
        public var isWatched: Bool
        public var topMaximumAge: TimeInterval
        public var topSampleCanBeReused: Bool

        public init(
            readsProcesses: Bool,
            isWatched: Bool,
            topMaximumAge: TimeInterval,
            topSampleCanBeReused: Bool
        ) {
            self.readsProcesses = readsProcesses
            self.isWatched = isWatched
            self.topMaximumAge = topMaximumAge
            self.topSampleCanBeReused = topSampleCanBeReused
        }
    }

    /// The decision for one tick. The tick reads the process list when it
    /// is the tick the popup opens on, or when memory_bar is Watched and
    /// the last read is at least fifteen seconds old (or never happened),
    /// or when a Memory Use Sample is due: none stored yet, or the newest
    /// one at least a sample interval old. `popupOpened` is the caller's
    /// edge, true only on the first tick after the popup opened, so the
    /// caller clears it once a read has started.
    public static func decision(
        at now: Date,
        popupIsOpen: Bool,
        popupOpened: Bool = false,
        wantedModifiedAt: Date?,
        lastProcessReadAt: Date?,
        newestMemoryUseSampleAt: Date?,
        topSampleAge: TimeInterval?
    ) -> Decision {
        let wantedIsFresh = wantedModifiedAt.map {
            now.timeIntervalSince($0) < wantedFreshness
        } ?? false
        let isWatched = popupIsOpen || wantedIsFresh
        let watchedReadDue = lastProcessReadAt.map {
            now.timeIntervalSince($0) >= watchedProcessReadInterval
        } ?? true
        let sampleDue = newestMemoryUseSampleAt.map {
            now.timeIntervalSince($0) >= MemoryUseRecord.sampleInterval
        } ?? true
        // While Watched the limit is the cache's own, so the two cannot
        // drift apart; while not Watched the ten minute limit above holds.
        let topMaximumAge = isWatched
            ? TopFootprintCache.maximumAge
            : topMaximumAgeWhileNotWatched
        return Decision(
            readsProcesses: popupOpened || (isWatched && watchedReadDue) || sampleDue,
            isWatched: isWatched,
            topMaximumAge: topMaximumAge,
            topSampleCanBeReused: topSampleAge.map { $0 <= topMaximumAge } ?? false
        )
    }
}
