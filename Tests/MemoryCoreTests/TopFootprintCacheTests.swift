import XCTest
import MemoryCore

/// A `top` sample costs about half a second, so one sample serves the three
/// second refresh until it ages out, and Refresh asks for a new one.
final class TopFootprintCacheTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000)

    func testSampleIsReusedWhileItIsFresh() {
        var cache = TopFootprintCache()
        _ = cache.sample(at: start) {
            TopMemorySample(footprints: [0: 20 * MemoryBytes.gigabyte])
        }
        let reused = cache.sample(at: start.addingTimeInterval(10)) {
            TopMemorySample(footprints: [0: 30 * MemoryBytes.gigabyte])
        }
        XCTAssertEqual(reused.footprints[0], 20 * MemoryBytes.gigabyte)
    }

    func testSampleIsReadAgainWhenItIs46SecondsOldAtThe45SecondLimit() {
        var cache = TopFootprintCache()
        _ = cache.sample(at: start) {
            TopMemorySample(footprints: [0: 20 * MemoryBytes.gigabyte])
        }
        let refreshed = cache.sample(at: start.addingTimeInterval(46), maximumAge: 45) {
            TopMemorySample(footprints: [0: 30 * MemoryBytes.gigabyte])
        }
        XCTAssertEqual(refreshed.footprints[0], 30 * MemoryBytes.gigabyte)
    }

    func testSampleIsReusedForNineMinutesWhenTheAllowedAgeIsTenMinutes() {
        var cache = TopFootprintCache()
        _ = cache.sample(at: start) {
            TopMemorySample(footprints: [0: 20 * MemoryBytes.gigabyte])
        }
        let reused = cache.sample(at: start.addingTimeInterval(9 * 60), maximumAge: 600) {
            TopMemorySample(footprints: [0: 30 * MemoryBytes.gigabyte])
        }
        XCTAssertEqual(reused.footprints[0], 20 * MemoryBytes.gigabyte)
    }

    func testSampleIsReadAgainAfterTenMinutesWhenTheAllowedAgeIsTenMinutes() {
        var cache = TopFootprintCache()
        _ = cache.sample(at: start) {
            TopMemorySample(footprints: [0: 20 * MemoryBytes.gigabyte])
        }
        let refreshed = cache.sample(at: start.addingTimeInterval(601), maximumAge: 600) {
            TopMemorySample(footprints: [0: 30 * MemoryBytes.gigabyte])
        }
        XCTAssertEqual(refreshed.footprints[0], 30 * MemoryBytes.gigabyte)
    }

    func testSampleIsReusedWhenItIsExactly45SecondsOldAtTheWatchedLimit() {
        var cache = TopFootprintCache()
        _ = cache.sample(at: start) {
            TopMemorySample(footprints: [0: 20 * MemoryBytes.gigabyte])
        }
        let reused = cache.sample(at: start.addingTimeInterval(45), maximumAge: 45) {
            TopMemorySample(footprints: [0: 30 * MemoryBytes.gigabyte])
        }
        XCTAssertEqual(reused.footprints[0], 20 * MemoryBytes.gigabyte)
    }

    func testSampleIsReusedWhenItIsExactly600SecondsOldAtTheNotWatchedLimit() {
        var cache = TopFootprintCache()
        _ = cache.sample(at: start) {
            TopMemorySample(footprints: [0: 20 * MemoryBytes.gigabyte])
        }
        let reused = cache.sample(at: start.addingTimeInterval(600), maximumAge: 600) {
            TopMemorySample(footprints: [0: 30 * MemoryBytes.gigabyte])
        }
        XCTAssertEqual(reused.footprints[0], 20 * MemoryBytes.gigabyte)
    }

    func testRefreshForcesANewSample() {
        var cache = TopFootprintCache()
        _ = cache.sample(at: start) {
            TopMemorySample(footprints: [0: 20 * MemoryBytes.gigabyte])
        }
        let forced = cache.sample(at: start.addingTimeInterval(5), force: true) {
            TopMemorySample(footprints: [0: 30 * MemoryBytes.gigabyte])
        }
        XCTAssertEqual(forced.footprints[0], 30 * MemoryBytes.gigabyte)
    }
}
