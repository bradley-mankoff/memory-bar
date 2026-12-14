import BarSnapshot
import XCTest
import MemoryCore

/// The Bar Snapshot builder in MemoryCore is the seam the app and the
/// memory-bar-snapshot command share: one memory reading in, one Bar Snapshot
/// (`bar-snapshot/1`) out. These tests hand it readings and check what a
/// caller sees — the Bar label, the eight figures, and the process list —
/// never how the reading was taken.
final class BarSnapshotBuilderTests: XCTestCase {
    private let generatedAt = Date(timeIntervalSince1970: 1_800_000_000)
    /// The locale and time zone every fixture build names, so the "Read"
    /// subtitle below is a fixed literal whatever locale or time zone the
    /// test Mac is in: en_US wording at UTC.
    private let readLocale = Locale(identifier: "en_US")
    private let readTimeZone = TimeZone(secondsFromGMT: 0)!
    /// 14:02:31 UTC on 2026-12-13, which en_US writes as "2:02:31 PM" —
    /// the same time style bar-kit's "Updated" line uses.
    private let processesReadAt = Date(timeIntervalSince1970: 1_797_170_551)

    /// This file's folder, the test target's, and the package's (the same
    /// three steps InstallTests takes from its file to the repo folder).
    private let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // MemoryCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // the package root

    func testSnapshotSourceTitleAndGeneratedAt() {
        let snapshot = build()

        XCTAssertEqual(snapshot.schema, "bar-snapshot/1")
        XCTAssertEqual(snapshot.source, "memory-bar")
        XCTAssertEqual(snapshot.title, "Memory")
        XCTAssertEqual(snapshot.generatedAt, generatedAt)
    }

    func testBarLabelTextShowsWholeGigabytesThenWholePercent() {
        let snapshot = build()

        XCTAssertEqual(snapshot.label.text, "47G \u{00B7} 46%")
    }

    func testBarLabelColorIsGreenBelowHalfOfPhysicalMemory() {
        let snapshot = build(memoryUsed: 32 * MemoryBytes.gigabyte - 1)

        XCTAssertEqual(snapshot.label.color, .green)
    }

    func testBarLabelColorIsYellowAtHalfOfPhysicalMemory() {
        let snapshot = build(memoryUsed: 32 * MemoryBytes.gigabyte)

        XCTAssertEqual(snapshot.label.color, .yellow)
    }

    func testBarLabelColorIsYellowAtSevenEighthsOfPhysicalMemory() {
        let snapshot = build(memoryUsed: 56 * MemoryBytes.gigabyte)

        XCTAssertEqual(snapshot.label.color, .yellow)
    }

    func testBarLabelColorIsRedAboveSevenEighthsOfPhysicalMemory() {
        let snapshot = build(memoryUsed: 56 * MemoryBytes.gigabyte + 1)

        XCTAssertEqual(snapshot.label.color, .red)
    }

    func testFiguresSectionHasMemoryIdAndEightFiguresInPopupOrder() throws {
        let section = try figuresSection(build())

        XCTAssertEqual(section.id, "memory")
        XCTAssertEqual(section.title, "Memory")
        XCTAssertEqual(
            section.items.map(\.id),
            ["memory-used", "physical-memory", "cached-files", "swap-used",
             "app-memory", "wired-memory", "compressed", "total-cpu-used"]
        )
        XCTAssertEqual(
            section.items.map(\.name),
            ["Memory Used", "Physical Memory", "Cached Files", "Swap Used",
             "App Memory", "Wired Memory", "Compressed", "Total CPU Used"]
        )
    }

    func testSizeFiguresCarryExactByteCountsUnitsAndPopupText() throws {
        let items = try figuresSection(build()).items

        // The popup texts are the literals Activity Monitor's precision gives
        // for whole gigabytes, written out rather than recomputed here.
        XCTAssertEqual(
            items.map(\.value.text),
            ["47.00 GB", "64.00 GB", "17.00 GB", "6.00 GB",
             "34.00 GB", "5.00 GB", "2.00 GB", "46%"]
        )
        XCTAssertEqual(
            items.dropLast().map(\.value.value),
            [Double(47 * MemoryBytes.gigabyte), Double(64 * MemoryBytes.gigabyte),
             Double(17 * MemoryBytes.gigabyte), Double(6 * MemoryBytes.gigabyte),
             Double(34 * MemoryBytes.gigabyte), Double(5 * MemoryBytes.gigabyte),
             Double(2 * MemoryBytes.gigabyte)]
        )
        XCTAssertEqual(items.map(\.value.unit), ["bytes", "bytes", "bytes", "bytes", "bytes", "bytes", "bytes", "%"])
    }

    func testTotalCPUUsedCarriesTheUnroundedPercent() throws {
        let cpu = try XCTUnwrap(figuresSection(build(totalCPUUsed: 0.462)).items.last)
        let percent = try XCTUnwrap(cpu.value.value)

        XCTAssertEqual(percent, 46.2, accuracy: 0.000_001)
        XCTAssertEqual(cpu.value.unit, "%")
        XCTAssertEqual(cpu.value.text, "46%")
    }

    func testProcessListColumnsAreSearchableNameAndRightAlignedFootprint() throws {
        let section = try listSection(build())

        XCTAssertEqual(section.id, "processes")
        XCTAssertEqual(section.title, "Processes")
        XCTAssertTrue(section.searchable)
        XCTAssertEqual(section.searchColumn, "name")
        XCTAssertEqual(section.columns.map(\.id), ["name", "footprint"])
        XCTAssertEqual(section.columns.map(\.title), ["Process Name", "Memory footprint"])
        XCTAssertEqual(section.columns.map(\.align), [nil, "right"])
    }

    func testProcessRowsAreLargestFirstWithRowIdsAndUnavailableLast() throws {
        let rows = try listSection(build()).rows

        // The reading hands the rows over unsorted, with one process no source
        // could measure; the Bar Snapshot ranks them as the popup does.
        XCTAssertEqual(rows.map(\.id), ["1", "2", "0"])
        XCTAssertEqual(rows.map { $0.cells["name"]?.text }, ["Xcode", "Safari", "kernel_task"])

        let xcode = try XCTUnwrap(rows.first?.cells["footprint"])
        XCTAssertEqual(xcode.value, Double(4 * MemoryBytes.gigabyte))
        XCTAssertEqual(xcode.unit, "bytes")
        XCTAssertEqual(xcode.text, "4.00 GB")

        let kernel = try XCTUnwrap(rows.last?.cells["footprint"])
        XCTAssertEqual(kernel.text, "Unavailable")
        XCTAssertNil(kernel.value)
        XCTAssertNil(kernel.unit)
    }

    func testNoteSaysSizesApproximateWhenSomeSizesCameFromTop() throws {
        let section = try listSection(build(sizesAreApproximate: true))

        XCTAssertEqual(section.note, "Sizes approximate")
    }

    func testNoteIsAbsentWhenEverySizeWasMeasuredExactly() throws {
        let section = try listSection(build(sizesAreApproximate: false))

        XCTAssertNil(section.note)
    }

    func testSubtitleSaysWhenTheProcessListWasRead() throws {
        let section = try listSection(build(processesReadAt: processesReadAt))

        // The space before PM is the narrow no-break space en_US puts there.
        XCTAssertEqual(section.subtitle, "Read 2:02:31\u{202F}PM")
    }

    func testSubtitleSaysReadingProcessesBeforeTheFirstRead() throws {
        // No process read time at all, which `build`'s fixture default would
        // hide, so this test calls the builder itself.
        let snapshot = BarSnapshotBuilder.make(
            reading: reading(memoryUsed: 47 * MemoryBytes.gigabyte, totalCPUUsed: 0.462),
            sizesAreApproximate: false,
            processesReadAt: nil,
            generatedAt: generatedAt,
            refreshSeconds: 60
        )

        let section = try listSection(snapshot)

        XCTAssertEqual(section.subtitle, "Reading processes\u{2026}")
    }

    func testRefreshSecondsIs15WhileWatched() {
        XCTAssertEqual(build(refreshSeconds: 15).refreshSeconds, 15)
    }

    func testRefreshSecondsIs60WhileNotWatched() {
        XCTAssertEqual(build(refreshSeconds: 60).refreshSeconds, 60)
    }

    func testBuiltSnapshotEncodesAndDecodesWithBarKitsDecoder() throws {
        let built = build()

        let decoded = try Snapshot.decode(built.encodedData())

        XCTAssertEqual(decoded, built)
    }

    func testBuiltSnapshotSectionsMatchBarKitsExampleMemoryBar() throws {
        let example = try Snapshot.decode(Data(contentsOf: exampleMemoryBarURL()))
        let built = build()

        XCTAssertEqual(built.sections.map(\.kind), example.sections.map(\.kind))
        XCTAssertEqual(built.sections.map(\.id), example.sections.map(\.id))
        XCTAssertEqual(
            try listSection(built).columns,
            try listSection(example).columns
        )
    }

    // MARK: - Fixtures

    /// A reading at 14:02:31 unless the test names another read time; the
    /// one test that needs no read time at all calls the builder itself.
    private func build(
        memoryUsed: UInt64 = 47 * MemoryBytes.gigabyte,
        totalCPUUsed: Double = 0.462,
        sizesAreApproximate: Bool = false,
        processesReadAt: Date? = nil,
        refreshSeconds: Int = 60
    ) -> Snapshot {
        BarSnapshotBuilder.make(
            reading: reading(memoryUsed: memoryUsed, totalCPUUsed: totalCPUUsed),
            sizesAreApproximate: sizesAreApproximate,
            processesReadAt: processesReadAt ?? self.processesReadAt,
            generatedAt: generatedAt,
            refreshSeconds: refreshSeconds,
            locale: readLocale,
            timeZone: readTimeZone
        )
    }

    private func reading(
        memoryUsed: UInt64,
        totalCPUUsed: Double
    ) -> MemoryReading {
        MemoryReading(
            totals: MemoryTotals(
                memoryUsed: memoryUsed,
                physicalMemory: 64 * MemoryBytes.gigabyte,
                cachedFiles: 17 * MemoryBytes.gigabyte,
                swapUsed: 6 * MemoryBytes.gigabyte,
                appMemory: 34 * MemoryBytes.gigabyte,
                wiredMemory: 5 * MemoryBytes.gigabyte,
                compressed: 2 * MemoryBytes.gigabyte,
                memoryPressure: .normal
            ),
            totalCPUUsed: totalCPUUsed,
            processes: [
                MemoryProcess(pid: 2, name: "Safari", footprintBytes: 512 * MemoryBytes.megabyte),
                MemoryProcess(pid: 0, name: "kernel_task", footprintBytes: nil),
                MemoryProcess(pid: 1, name: "Xcode", footprintBytes: 4 * MemoryBytes.gigabyte),
            ]
        )
    }

    private func figuresSection(_ snapshot: Snapshot) throws -> FiguresSection {
        guard case .figures(let section) = snapshot.sections.first else {
            XCTFail("the first section is not the figures section")
            throw NSError(domain: "BarSnapshotBuilderTests", code: 1)
        }
        return section
    }

    /// bar-kit's Example memory-bar.json in the checkout SwiftPM resolved
    /// for this package, under the package root in `.build/checkouts`.
    private func exampleMemoryBarURL() -> URL {
        packageRoot.appendingPathComponent(".build/checkouts/bar-kit/Examples/memory-bar.json")
    }
}
