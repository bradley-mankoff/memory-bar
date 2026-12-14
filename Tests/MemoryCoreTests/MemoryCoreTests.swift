import XCTest
import MemoryCore

/// The refresh decision: bar-kit's RefreshSchedule owns when a refresh
/// happens and whether memory-bar is Watched at that moment, so this
/// decision only says whether that refresh reads the process list, and how
/// old a `top` sample it may reuse while doing so. The times are fixed
/// dates, as in TopFootprintCacheTests, and every bound is the literal the
/// Spec names (a minute for a Memory Use Sample, 45 seconds and 10 minutes
/// for top reuse) rather than the code's own constant, so a changed
/// constant fails here. Each test checks one thing, so a failure names the
/// one rule that broke.
final class MemoryCoreTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testWhileWatchedARefreshReadsTheProcessList() {
        let decision = decision(
            isWatched: true,
            newestMemoryUseSampleAt: start
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testWhileNotWatchedARefreshDoesNotReadTheProcessListWhenNoSampleIsDue() {
        let decision = decision(
            isWatched: false,
            newestMemoryUseSampleAt: start.addingTimeInterval(-59)
        )

        XCTAssertFalse(decision.readsProcesses)
    }

    func testWhileNotWatchedARefreshReadsTheProcessListWhenASampleIsDue() {
        let decision = decision(
            isWatched: false,
            newestMemoryUseSampleAt: start.addingTimeInterval(-60)
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testTheFirstRefreshSinceLaunchReadsTheProcessList() {
        // A Memory Use Sample from just before relaunch can still be fresh,
        // so only the first-refresh fact makes this refresh read.
        let decision = decision(
            isWatched: false,
            isFirstRefresh: true,
            newestMemoryUseSampleAt: start
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testARefreshWithNoStoredSampleReadsTheProcessList() {
        let decision = decision(
            isWatched: false,
            newestMemoryUseSampleAt: nil
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testWhileWatchedTopReuseIsLimitedTo45Seconds() {
        let decision = decision(
            isWatched: true,
            newestMemoryUseSampleAt: start
        )

        XCTAssertEqual(decision.topMaximumAge, 45)
    }

    func testWhileNotWatchedTopReuseIsLimitedTo600Seconds() {
        let decision = decision(
            isWatched: false,
            newestMemoryUseSampleAt: start
        )

        XCTAssertEqual(decision.topMaximumAge, 600)
    }

    private func decision(
        isWatched: Bool,
        isFirstRefresh: Bool = false,
        newestMemoryUseSampleAt: Date?
    ) -> MemoryCore.Decision {
        MemoryCore.decision(
            at: start,
            isWatched: isWatched,
            isFirstRefresh: isFirstRefresh,
            newestMemoryUseSampleAt: newestMemoryUseSampleAt
        )
    }
}
