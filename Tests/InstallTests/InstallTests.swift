import Foundation
import XCTest

/// The seam is installation: these tests run `install.sh` on a temporary Mac, with
/// stand-ins on PATH for the three commands install reaches outside the checkout (the
/// Swift toolchain, codesign and launchctl), and read back the app bundle, the login job
/// and what install asked of launchd. Nothing here looks inside `install.sh`, and the
/// live launchd is never called: the stand-in answers every `launchctl` call. The
/// script runs from a copy in a temporary checkout, so the build it drives and the
/// files it writes stay on the temporary Mac.
private let label = "com.bradley-mankoff.memory-bar"
private let oldLabel = "com.bradley-mankoff.memorybar"

/// This file's folder, the package's, and the repo the package sits in.
private let repoFolder = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()  // InstallTests
    .deletingLastPathComponent()  // Tests
    .deletingLastPathComponent()  // the repo

/// The name, inside a temporary Mac's HOME, of the file where the launchd stand-in
/// remembers the jobs it has loaded, one label a line.
private let loadedJobsFileName = ".launchctl-loaded"

/// A stand-in at one edge of the system: a command that writes down how it was called.
private func writeStandIn(at path: URL, _ body: String) throws {
    try FileManager.default.createDirectory(
        at: path.deletingLastPathComponent(), withIntermediateDirectories: true
    )
    try ("#!/bin/sh\n" + body + "\n").write(to: path, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: path.path
    )
}

/// One temporary Mac: a HOME, a checkout holding this install's script, and a bin
/// folder whose commands answer for the Swift toolchain, codesign and launchctl. A test
/// reads the files install left in HOME and the log each stand-in wrote.
private struct TemporaryMac {
    let root: URL
    let home: URL
    let checkout: URL
    let bin: URL
    let logs: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("memory-bar-install-\(UUID().uuidString)")
        home = root.appendingPathComponent("home")
        checkout = root.appendingPathComponent("checkout")
        bin = root.appendingPathComponent("bin")
        logs = root.appendingPathComponent("logs")
        for folder in [
            home.appendingPathComponent("Library/LaunchAgents"), checkout, bin, logs,
        ] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try FileManager.default.copyItem(
            at: repoFolder.appendingPathComponent("install.sh"),
            to: checkout.appendingPathComponent("install.sh")
        )

        // Swift, as far as install can tell: a release build leaves the product in
        // .build/release, where install copies it from. SWIFT_BUILD_FAILS makes a Mac that
        // cannot build.
        try writeStandIn(
            at: bin.appendingPathComponent("swift"),
            """
            printf '%s\\n' "$*" >> "\(logs.appendingPathComponent("swift").path)"
            [ -z "${SWIFT_BUILD_FAILS:-}" ] || exit 1
            mkdir -p .build/release
            printf '#!/bin/sh\\nexit 0\\n' > .build/release/MemoryBar
            chmod +x .build/release/MemoryBar
            """
        )

        try writeStandIn(
            at: bin.appendingPathComponent("codesign"),
            """
            printf '%s\\n' "$*" >> "\(logs.appendingPathComponent("codesign").path)"
            exit 0
            """
        )

        // launchd, as far as install can tell: a job it bootstraps is loaded until it
        // is booted out, so a print says whether a label is loaded. The log is what
        // install asked; the state file is what the Mac has loaded.
        try writeStandIn(
            at: bin.appendingPathComponent("launchctl"),
            """
            printf '%s\\n' "$*" >> "\(logs.appendingPathComponent("launchctl").path)"
            label_of() { printf '%s' "$1" | sed 's|.*/||'; }
            loaded=$HOME/\(loadedJobsFileName)
            touch "$loaded"
            case $1 in
            print)
            \tlabel=$(label_of "$2")
            \tgrep -qxF "$label" "$loaded"
            \texit $?
            \t;;
            bootstrap)
            \tlabel=$(basename "$3" .plist)
            \tgrep -qxF "$label" "$loaded" || printf '%s\\n' "$label" >> "$loaded"
            \t;;
            bootout)
            \tlabel=$(label_of "$2")
            \tgrep -vxF "$label" "$loaded" > "$loaded.new" || true
            \tmv "$loaded.new" "$loaded"
            \t;;
            esac
            exit 0
            """
        )
    }

    /// Runs install.sh on this Mac, as `./install.sh` would: its own HOME and the
    /// stand-ins first on PATH.
    @discardableResult
    func install() throws -> (status: Int32, output: String) {
        try runInstall(environment: [:])
    }

    /// Runs install.sh on a Mac whose Swift build fails.
    @discardableResult
    func installWithFailingBuild() throws -> (status: Int32, output: String) {
        try runInstall(environment: ["SWIFT_BUILD_FAILS": "1"])
    }

    private func runInstall(environment: [String: String]) throws -> (status: Int32, output: String) {
        var values = [
            "HOME": home.path,
            "PATH": "\(bin.path):/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        for (key, value) in environment { values[key] = value }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [checkout.appendingPathComponent("install.sh").path]
        process.currentDirectoryURL = home
        process.environment = values
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// What a stand-in was called with, one call a line. A stand-in never run leaves no log.
    func calls(_ name: String) throws -> [String] {
        let path = logs.appendingPathComponent(name)
        guard let text = try? String(contentsOf: path, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }

    /// What install asked launchd with one verb, such as `bootout` or `bootstrap`.
    func launchctlCalls(_ verb: String) throws -> [String] {
        try calls("launchctl").filter { $0.hasPrefix("\(verb) ") }
    }

    func read(_ file: URL) throws -> String {
        try String(contentsOf: file, encoding: .utf8)
    }

    var app: URL { home.appendingPathComponent("Applications/MemoryBar.app") }
    var binary: URL { app.appendingPathComponent("Contents/MacOS/MemoryBar") }
    var jobPath: URL { home.appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    var oldJobPath: URL { home.appendingPathComponent("Library/LaunchAgents/\(oldLabel).plist") }

    /// The launchd domain the login job lives in: this user's GUI session.
    var launchdDomain: String { "gui/\(getuid())" }

    /// The labels the stand-in launchd has loaded.
    var loadedLabels: [String] {
        let text = (try? read(home.appendingPathComponent(loadedJobsFileName))) ?? ""
        return text.split(separator: "\n").map(String.init)
    }

    /// The plist the old login job name left on a Mac.
    func writeEarlierPlist() throws {
        try "the old login job\n".write(
            to: oldJobPath, atomically: true, encoding: .utf8
        )
    }

    /// The old login job loaded in the stand-in launchd, as it is on a Mac that
    /// installed under the old name and has not logged out since.
    func loadEarlierJob() throws {
        try "\(oldLabel)\n".write(
            to: home.appendingPathComponent(loadedJobsFileName),
            atomically: true, encoding: .utf8
        )
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

final class InstallTests: XCTestCase {
    private var mac: TemporaryMac!

    override func setUpWithError() throws {
        mac = try TemporaryMac()
    }

    override func tearDownWithError() throws {
        mac.remove()
    }

    /// A Mac with no earlier install gets MemoryBar.app carrying the memory-bar
    /// bundle id, and a login job carrying the same name.
    func testFreshInstallWritesTheBundleIdAndLoginJobLabel() throws {
        let result = try mac.install()

        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertTrue(
            FileManager.default.isExecutableFile(atPath: mac.binary.path),
            "the built app is in the bundle"
        )
        let info = try mac.read(mac.app.appendingPathComponent("Contents/Info.plist"))
        XCTAssertTrue(
            info.contains("<key>CFBundleIdentifier</key><string>\(label)</string>"),
            "the bundle id is the login job's label"
        )
        let job = try mac.read(mac.jobPath)
        XCTAssertTrue(
            job.contains("<key>Label</key><string>\(label)</string>"),
            "and the login job carries the same name"
        )
    }

    /// A Mac with no earlier install loads the memory-bar login job, and no other.
    func testFreshInstallLoadsOnlyTheNewLoginJob() throws {
        let result = try mac.install()

        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertEqual(
            try mac.launchctlCalls("bootstrap"),
            ["bootstrap \(mac.launchdDomain) \(mac.jobPath.path)"],
            "the memory-bar job is the one loaded"
        )
        XCTAssertEqual(mac.loadedLabels, [label])
    }

    /// A Mac that installed under the old name has one menu bar item when install runs:
    /// the old job is stopped, so only the memory-bar job stays loaded.
    func testInstallingOverALoadedOldLoginJobStopsIt() throws {
        try mac.writeEarlierPlist()
        try mac.loadEarlierJob()

        let result = try mac.install()

        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertTrue(
            try mac.launchctlCalls("bootout").contains(
                "bootout \(mac.launchdDomain)/\(oldLabel)"
            ),
            "the \(oldLabel) login job is stopped"
        )
        XCTAssertEqual(
            mac.loadedLabels, [label],
            "and the memory-bar job is the one launchd has loaded"
        )
    }

    /// The old job's plist goes as well, so it does not come back at the next login,
    /// and the memory-bar job's plist is written in its place.
    func testInstallingOverALoadedOldLoginJobDeletesItsPlist() throws {
        try mac.writeEarlierPlist()
        try mac.loadEarlierJob()

        let result = try mac.install()

        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: mac.oldJobPath.path),
            "its plist is deleted, so it does not come back at login"
        )
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: mac.jobPath.path),
            "with its login job's plist written"
        )
    }

    /// The old job's plist on its own also goes: a job launchd has not loaded yet this
    /// login would still be loaded at the next login if its plist stayed.
    func testInstallingOverAnOldPlistWithNoLoadedJobDeletesThePlist() throws {
        try mac.writeEarlierPlist()

        let result = try mac.install()

        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: mac.oldJobPath.path),
            "the old plist is deleted"
        )
        XCTAssertEqual(mac.loadedLabels, [label])
    }

    /// The old install goes only once the build has succeeded, so a Mac that cannot
    /// build keeps the menu bar item it has.
    func testABuildThatFailsLeavesTheOldJobAndItsPlistAlone() throws {
        try mac.writeEarlierPlist()
        try mac.loadEarlierJob()

        let result = try mac.installWithFailingBuild()

        XCTAssertNotEqual(result.status, 0, result.output)
        XCTAssertTrue(
            FileManager.default.fileExists(atPath: mac.oldJobPath.path),
            "the old plist stays"
        )
        XCTAssertEqual(mac.loadedLabels, [oldLabel], "and the old job stays loaded")
        XCTAssertTrue(
            try mac.launchctlCalls("bootstrap").isEmpty,
            "and no new job is loaded"
        )
    }
}
