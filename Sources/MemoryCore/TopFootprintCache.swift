import Foundation

/// Keeps the last `top` sample because the subprocess costs about half a
/// second. Refresh passes `force` to sample the process table again, and
/// the caller passes the age its tick decision allows, which is 45 seconds
/// while memory_bar is Watched and ten minutes while it is not.
public struct TopFootprintCache: Sendable {
    /// Long enough that `top` runs about once a minute, short enough that the
    /// roughly 280 protected rows do not drift far from Activity Monitor.
    public static let maximumAge: TimeInterval = 45

    private var sampled: (value: TopMemorySample, at: Date)?

    public init() {}

    /// How old the held sample is at `now`, or nil when none was read yet.
    /// The tick decision compares this with the age it allows, so the cache
    /// stays the one place that knows when its sample was taken.
    public func age(at now: Date) -> TimeInterval? {
        sampled.map { now.timeIntervalSince($0.at) }
    }

    /// The sample to use now, reading a new one only when the cache is empty or
    /// older than the allowed `maximumAge`, or when `force` is set.
    public mutating func sample(
        at now: Date,
        force: Bool = false,
        maximumAge: TimeInterval = TopFootprintCache.maximumAge,
        read: () -> TopMemorySample
    ) -> TopMemorySample {
        if !force, let sampled, now.timeIntervalSince(sampled.at) <= maximumAge {
            return sampled.value
        }
        let value = read()
        sampled = (value, now)
        return value
    }
}
