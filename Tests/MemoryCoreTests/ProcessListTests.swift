import XCTest
import MemoryCore

final class ProcessListTests: XCTestCase {
    private var sample: [MemoryProcess] {
        [
            MemoryProcess(pid: 3, name: "Safari", footprintBytes: 512 * MemoryBytes.megabyte),
            MemoryProcess(pid: 1, name: "Xcode", footprintBytes: 4 * MemoryBytes.gigabyte),
            MemoryProcess(pid: 2, name: "Terminal", footprintBytes: 1 * MemoryBytes.gigabyte),
        ]
    }

    func testProcessesSortLargestMemoryFootprintFirst() {
        XCTAssertEqual(ProcessList.ranked(sample).map(\.name), ["Xcode", "Terminal", "Safari"])
    }

    func testRowsFromLiveReadingsAreRankedLargestFootprintFirst() {
        let readings = [
            ProcessReading(pid: 30, displayName: "Safari", footprintBytes: 512 * MemoryBytes.megabyte),
            ProcessReading(pid: 10, displayName: "Xcode", footprintBytes: 4 * MemoryBytes.gigabyte),
            ProcessReading(pid: 20, displayName: "Terminal", footprintBytes: 1 * MemoryBytes.gigabyte),
        ]
        XCTAssertEqual(ProcessList.rows(from: readings).map(\.name), ["Xcode", "Terminal", "Safari"])
    }

    func testRowsWithoutAFootprintSortAfterMeasuredRows() {
        let readings = [
            ProcessReading(pid: 600, displayName: "WindowServer", footprintBytes: nil),
            ProcessReading(pid: 500, displayName: "Finder", footprintBytes: 40 * MemoryBytes.megabyte),
        ]
        let rows = ProcessList.rows(from: readings)
        XCTAssertEqual(rows.map(\.name), ["Finder", "WindowServer"])
        XCTAssertNil(rows.last?.footprintBytes)
    }

    func testRowsWithTheSameNameStayApartByPid() {
        let readings = [
            ProcessReading(pid: 100, displayName: "Safari Web Content", footprintBytes: 2 * MemoryBytes.gigabyte),
            ProcessReading(pid: 101, displayName: "Safari Web Content", footprintBytes: 1 * MemoryBytes.gigabyte),
        ]
        XCTAssertEqual(ProcessList.rows(from: readings).map(\.id), [100, 101])
    }

    // Narrowing by the Search field is bar-kit's: BarSnapshotModelTests
    // checks the rows its model narrows to, at the seam where the popup
    // now filters.
}
