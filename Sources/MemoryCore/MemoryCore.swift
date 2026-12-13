import Foundation

/// The per-tick decision MemoryStore asks for: whether this tick reads the
/// memory totals (with Total CPU Used and the Bar label they drive),
/// whether it also reads the whole process list, and how old a `top`
/// sample it may reuse while doing so. A caller passes the facts it holds
/// (the time now from its clock, the popup state from the popup, the
/// Wanted file's modification time from `WantedFile`, and the last reads
/// and newest Memory Use Sample it already tracks) and gets this answer
/// back, so the rules live here rather than in the store.
public enum MemoryCore {
    /// While Watched the process list is read at most this often, and the
    /// totals, Total CPU Used and Bar label are read at most this often
    /// from the last totals refresh: the fifteen second cadence every bar
    /// follows while someone is looking, shared so the two cannot drift
    /// apart.
    public static let watchedProcessReadInterval: TimeInterval = 15

    /// While not Watched the totals, Total CPU Used and Bar label are read
    /// at most this often, measured from the last totals refresh.
    public static let totalsReadInterval: TimeInterval = 60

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

    /// Whether this tick reads the totals, whether it reads the process
    /// list, and how old a `top` sample may be reused on this tick.
    public struct Decision: Equatable, Sendable {
        public var readsTotals: Bool
        public var readsProcesses: Bool
        public var topMaximumAge: TimeInterval

        public init(
            readsTotals: Bool,
            readsProcesses: Bool,
            topMaximumAge: TimeInterval
        ) {
            self.readsTotals = readsTotals
            self.readsProcesses = readsProcesses
            self.topMaximumAge = topMaximumAge
        }
    }

    /// The decision for one tick. The tick reads the totals, Total CPU
    /// Used and the Bar label when it is the tick the popup opens on, or
    /// when the last totals refresh is at least fifteen seconds old while
    /// Watched (or never happened) or at least sixty seconds old while not
    /// Watched, or when a Memory Use Sample is due, so the sample stores
    /// totals read on the same tick as its processes. The tick reads the
    /// process list when it is the tick the popup opens on, or when
    /// memory-bar is Watched and the last read is at least fifteen seconds
    /// old (or never happened), or when a Memory Use Sample is due: none
    /// stored yet, or the newest one at least a sample interval old.
    /// `popupOpened` is the caller's edge, true only on the first tick
    /// after the popup opened, so the caller clears it once a read has
    /// started.
    public static func decision(
        at now: Date,
        popupIsOpen: Bool,
        popupOpened: Bool = false,
        wantedModifiedAt: Date?,
        lastProcessReadAt: Date?,
        lastTotalsReadAt: Date?,
        newestMemoryUseSampleAt: Date?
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
        let totalsIntervalDue = lastTotalsReadAt.map {
            now.timeIntervalSince($0) >= (isWatched ? watchedProcessReadInterval : totalsReadInterval)
        } ?? true
        // While Watched the limit is the cache's own, so the two cannot
        // drift apart; while not Watched the ten minute limit above holds.
        let topMaximumAge = isWatched
            ? TopFootprintCache.maximumAge
            : topMaximumAgeWhileNotWatched
        return Decision(
            readsTotals: popupOpened || totalsIntervalDue || sampleDue,
            readsProcesses: popupOpened || (isWatched && watchedReadDue) || sampleDue,
            topMaximumAge: topMaximumAge
        )
    }
}
