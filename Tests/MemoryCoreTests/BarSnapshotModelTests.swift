import BarKitUI
import BarSnapshot
import XCTest
import MemoryCore

/// The seam the app crosses when it draws through bar-kit: a Bar Snapshot
/// built by MemoryCore's builder, handed to bar-kit's `BarSnapshotModel`.
/// These tests check what the model carries for the Bar label and for
/// the popup's process list — the Bar label text and color the Bar label
/// view draws, and the rows the Search field narrows to — never how
/// either value was built behind that seam. bar-kit's `BarSnapshotModel`
/// runs on the main actor, so the whole suite is marked `@MainActor`.
@MainActor
final class BarSnapshotModelTests: XCTestCase {
    func testModelCarriesTheBarLabelTextOfTheHandedInSnapshot() {
        let model = BarSnapshotModel()
        model.setSnapshot(builtSnapshot())

        XCTAssertEqual(model.snapshot?.label.text, "47G \u{00B7} 46%")
    }

    func testModelCarriesTheBarLabelColorOfTheHandedInSnapshot() {
        let model = BarSnapshotModel()
        model.setSnapshot(builtSnapshot())

        XCTAssertEqual(model.snapshot?.label.color, .yellow)
    }

    func testSearchFieldNarrowsTheProcessRowsByProcessName() throws {
        let model = BarSnapshotModel()
        model.setSnapshot(builtSnapshot())
        let list = try listSection(model.snapshot)

        model.setSearchText("SAF", for: list)

        XCTAssertEqual(
            model.visibleRows(in: list).map { $0.cells["name"]?.text },
            ["Safari"]
        )
    }

    // MARK: - Fixtures

    private let snapshotDate = Date(timeIntervalSince1970: 1_800_000_000)

    /// The worked example the builder tests use: 47 of 64 GB used (yellow),
    /// 46.2% Total CPU Used, and three processes handed over unsorted.
    private func builtSnapshot() -> Snapshot {
        BarSnapshotBuilder.make(
            reading: MemoryReading(
                totals: MemoryTotals(
                    memoryUsed: 47 * MemoryBytes.gigabyte,
                    physicalMemory: 64 * MemoryBytes.gigabyte,
                    cachedFiles: 17 * MemoryBytes.gigabyte,
                    swapUsed: 6 * MemoryBytes.gigabyte,
                    appMemory: 34 * MemoryBytes.gigabyte,
                    wiredMemory: 5 * MemoryBytes.gigabyte,
                    compressed: 2 * MemoryBytes.gigabyte,
                    memoryPressure: .normal
                ),
                totalCPUUsed: 0.462,
                processes: [
                    MemoryProcess(pid: 2, name: "Safari", footprintBytes: 512 * MemoryBytes.megabyte),
                    MemoryProcess(pid: 0, name: "kernel_task", footprintBytes: nil),
                    MemoryProcess(pid: 1, name: "Xcode", footprintBytes: 4 * MemoryBytes.gigabyte),
                ]
            ),
            sizesAreApproximate: false,
            processesReadAt: snapshotDate,
            generatedAt: snapshotDate,
            refreshSeconds: 60
        )
    }

}

/// The last section of a Bar Snapshot as its list section, shared by the
/// builder and model tests here rather than copied into each file.
extension XCTestCase {
    func listSection(_ snapshot: Snapshot?) throws -> ListSection {
        guard let snapshot, case .list(let section) = snapshot.sections.last else {
            XCTFail("the last section is not the list section")
            throw NSError(domain: "BarSnapshotTests", code: 1)
        }
        return section
    }
}
