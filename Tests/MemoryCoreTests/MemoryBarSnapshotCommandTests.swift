import BarSnapshot
import XCTest

/// The memory-bar-snapshot command at its public seam: a person runs the
/// built executable and reads one JSON document on standard output. These
/// tests run the real command on the test Mac, as LiveProcessesTests reads
/// the real process table, and decode its output with bar-kit's decoder.
final class MemoryBarSnapshotCommandTests: XCTestCase {
    /// This file's folder, the test target's, and the package's (the same
    /// three steps InstallTests takes from its file to the repo folder).
    private let packageRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // MemoryCoreTests
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // the package root

    func testCommandPrintsOneFreshBarSnapshotAndExitsZero() throws {
        let result = try runCommand()

        XCTAssertEqual(result.exitCode, 0, "standard error was: \(result.standardError)")
        let snapshot = try Snapshot.decode(result.standardOutput)
        XCTAssertEqual(snapshot.source, "memory-bar")
        XCTAssertEqual(snapshot.title, "Memory")
    }

    func testCommandListsProcessesInAWorkingProcessList() throws {
        let result = try runCommand()
        let snapshot = try Snapshot.decode(result.standardOutput)
        let processes = try XCTUnwrap(
            snapshot.sections.compactMap { section -> ListSection? in
                guard case .list(let list) = section else { return nil }
                return list
            }.first,
            "the command printed no process list section"
        )

        XCTAssertFalse(processes.rows.isEmpty)
    }

    /// The command's own work, measured as CPU time, so the bound holds on a
    /// busy Mac. Its wall-clock time follows the load of every other process,
    /// and ran from about 0.7 seconds to over 4 seconds during one check.
    func testCommandUsesUnderThreeSecondsOfCPU() throws {
        let before = childCPUSeconds()
        _ = try runCommand()
        let used = childCPUSeconds() - before

        XCTAssertLessThan(used, 3, "the command used \(used) CPU seconds")
    }

    /// A loose wall-clock bound, so a command that takes minutes still fails.
    func testCommandFinishesWithinThirtySeconds() throws {
        let started = Date()
        _ = try runCommand()
        let elapsed = Date().timeIntervalSince(started)

        XCTAssertLessThan(elapsed, 30, "the command took \(elapsed) seconds")
    }

    // MARK: - Running the built command

    private struct Result {
        var exitCode: Int32
        var standardOutput: Data
        var standardError: String
    }

    private func runCommand() throws -> Result {
        let process = Process()
        process.executableURL = try commandURL()
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let errorData = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Result(
            exitCode: process.terminationStatus,
            standardOutput: data,
            standardError: String(decoding: errorData, as: UTF8.self)
        )
    }

    /// User plus system CPU seconds of every child this test process has
    /// waited for so far, which includes the command and the `top` it waits for.
    private func childCPUSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_CHILDREN, &usage)
        return seconds(usage.ru_utime) + seconds(usage.ru_stime)
    }

    /// Seconds in a `rusage` time value: the whole seconds plus microseconds.
    private func seconds(_ time: timeval) -> Double {
        Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
    }

    /// The built memory-bar-snapshot under the package root, in `.build/debug`
    /// where `swift build` puts it before `swift test` runs (`.build/release`
    /// for a release run).
    private func commandURL() throws -> URL {
        for configuration in ["debug", "release"] {
            let url = packageRoot.appendingPathComponent(".build/\(configuration)/memory-bar-snapshot")
            if FileManager.default.isExecutableFile(atPath: url.path) {
                return url
            }
        }
        XCTFail("memory-bar-snapshot is not built; run swift build first")
        throw NSError(domain: "MemoryBarSnapshotCommandTests", code: 1)
    }
}
