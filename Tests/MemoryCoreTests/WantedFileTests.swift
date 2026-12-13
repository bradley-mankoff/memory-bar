import XCTest
import MemoryCore

/// The Wanted file reader: memory_bar only reads the file, and the status
/// page renews it while its Memory page is open, so its modification time
/// is the whole message.
final class WantedFileTests: XCTestCase {
    private var fileURL: URL!

    override func setUpWithError() throws {
        fileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathComponent("memory-bar.wanted")
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: fileURL.deletingLastPathComponent())
    }

    func testModificationTimeComesFromTheFileTheTestTimed() throws {
        try Data().write(to: fileURL)
        let timed = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.setAttributes(
            [.modificationDate: timed],
            ofItemAtPath: fileURL.path
        )

        let read = try XCTUnwrap(WantedFile.modificationTime(at: fileURL))

        XCTAssertEqual(read.timeIntervalSince(timed), 0, accuracy: 1)
    }

    func testAMissingFileHasNoModificationTime() {
        XCTAssertNil(WantedFile.modificationTime(at: fileURL))
    }
}
