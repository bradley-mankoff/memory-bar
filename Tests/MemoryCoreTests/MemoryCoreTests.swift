import XCTest
import MemoryCore

/// The tick decision: the Bar label and totals stay on the three second
/// timer either way, and this type says whether the tick also reads the
/// whole process list, and how old a `top` sample it may reuse. The times
/// are fixed dates, as in TopFootprintCacheTests, and every bound is the
/// literal the Bead names (15 seconds, a minute, 45 seconds, 10 minutes)
/// rather than the code's own constant, so a changed constant fails here.
/// Each test checks one thing, so a failure names the one rule that broke.
final class MemoryCoreTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    func testPopupOpenReadsTheProcessListWhenTheLastReadIs15SecondsOld() {
        let decision = decision(
            popupIsOpen: true,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testPopupOpenDoesNotReadTheProcessListWhenTheLastReadIs14SecondsOld() {
        let decision = decision(
            popupIsOpen: true,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-14),
            newestMemoryUseSampleAt: start
        )

        XCTAssertFalse(decision.readsProcesses)
    }

    func testTheTickThePopupOpensOnReadsTheProcessListAtOnce() {
        let decision = decision(
            popupIsOpen: true,
            popupOpened: true,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-1),
            newestMemoryUseSampleAt: start
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testAWantedFile59SecondsOldReadsTheProcessListWhenTheLastReadIs15SecondsOld() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: start.addingTimeInterval(-59),
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testAWantedFile59SecondsOldLimitsTopReuseTo45Seconds() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: start.addingTimeInterval(-59),
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertEqual(decision.topMaximumAge, 45)
    }

    func testAWantedFile61SecondsOldDoesNotReadTheProcessListWhenTheLastReadIs15SecondsOld() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: start.addingTimeInterval(-61),
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertFalse(decision.readsProcesses)
    }

    func testAWantedFile61SecondsOldLimitsTopReuseTo600Seconds() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: start.addingTimeInterval(-61),
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertEqual(decision.topMaximumAge, 600)
    }

    func testAMissingWantedFileDoesNotReadTheProcessListWhenTheLastReadIs15SecondsOld() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertFalse(decision.readsProcesses)
    }

    func testAMissingWantedFileLimitsTopReuseTo600Seconds() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertEqual(decision.topMaximumAge, 600)
    }

    func testWhileNotWatchedTheProcessListIsNotReadWhenNoSampleIsDue() {
        // The last read is two minutes old, so only the missing sample
        // keeps this tick from reading.
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-120),
            newestMemoryUseSampleAt: start.addingTimeInterval(-59)
        )

        XCTAssertFalse(decision.readsProcesses)
    }

    func testWhileNotWatchedTheProcessListIsReadWhenASampleIsDue() {
        // The last read is recent, so only the due sample makes this tick
        // read again.
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-10),
            newestMemoryUseSampleAt: start.addingTimeInterval(-60)
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    func testWhileNotWatchedTopReuseIsLimitedTo600Seconds() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-60),
            newestMemoryUseSampleAt: start.addingTimeInterval(-60)
        )

        XCTAssertEqual(decision.topMaximumAge, 600)
    }

    func testWhileWatchedTopReuseIsLimitedTo45Seconds() {
        let decision = decision(
            popupIsOpen: true,
            wantedModifiedAt: nil,
            lastProcessReadAt: start.addingTimeInterval(-15),
            newestMemoryUseSampleAt: start
        )

        XCTAssertEqual(decision.topMaximumAge, 45)
    }

    func testTheFirstTickReadsTheProcessListWhenNothingWasReadOrSampledYet() {
        let decision = decision(
            popupIsOpen: false,
            wantedModifiedAt: nil,
            lastProcessReadAt: nil,
            newestMemoryUseSampleAt: nil
        )

        XCTAssertTrue(decision.readsProcesses)
    }

    private func decision(
        popupIsOpen: Bool,
        popupOpened: Bool = false,
        wantedModifiedAt: Date?,
        lastProcessReadAt: Date?,
        newestMemoryUseSampleAt: Date?
    ) -> MemoryCore.Decision {
        MemoryCore.decision(
            at: start,
            popupIsOpen: popupIsOpen,
            popupOpened: popupOpened,
            wantedModifiedAt: wantedModifiedAt,
            lastProcessReadAt: lastProcessReadAt,
            newestMemoryUseSampleAt: newestMemoryUseSampleAt
        )
    }
}
