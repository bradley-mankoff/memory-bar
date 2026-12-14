import Foundation
import XCTest

/// The seam is installation: these tests run `install.sh` on a temporary Mac, with
/// stand-ins on PATH for the commands install reaches outside the checkout (the
/// Swift toolchain, codesign and launchctl), and read back the app bundle, the login
/// job, the memory-bar-snapshot command in ~/.local/bin and what install asked of
/// launchd. Nothing here looks inside `install.sh`, and the live launchd is never
/// called: the stand-in answers every `launchctl` call. The script runs from a copy
/// in a temporary checkout, beside a copy of bar-kit's own `scripts/install-bar.sh`
/// in the `.build/checkouts/bar-kit` folder `install.sh` resolves to, so the careful
/// install steps bar-kit carries are the ones under test, not a stand-in for them.
private let appName = "MemoryBar"
private let label = "com.bradley-mankoff.memory-bar"
private let commandName = "memory-bar-snapshot"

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

/// Copies one script from the repo into the temporary checkout, executable, as
/// install.sh and bar-kit's shared script both arrive there.
private func copyScript(from source: URL, to destination: URL) throws {
    try FileManager.default.createDirectory(
        at: destination.deletingLastPathComponent(), withIntermediateDirectories: true
    )
    try FileManager.default.copyItem(at: source, to: destination)
    try FileManager.default.setAttributes(
        [.posixPermissions: 0o755], ofItemAtPath: destination.path
    )
}

/// One temporary Mac: a HOME, a checkout holding this install's script (and bar-kit's
/// shared script where `install.sh` runs it from), and a bin folder whose commands
/// answer for the Swift toolchain, codesign and launchctl. A test reads the files
/// install left in HOME and the log each stand-in wrote.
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
        try copyScript(
            from: repoFolder.appendingPathComponent("install.sh"),
            to: checkout.appendingPathComponent("install.sh")
        )

        // bar-kit's shared script, where SwiftPM's resolve in install.sh leaves it:
        // .build/checkouts/bar-kit inside the checkout the script builds. The copy in
        // this repo's own .build is the one `swift test` resolved for this package.
        let sharedScriptSource = repoFolder
            .appendingPathComponent(".build/checkouts/bar-kit/scripts/install-bar.sh")
        guard FileManager.default.fileExists(atPath: sharedScriptSource.path) else {
            throw NSError(
                domain: "InstallTests", code: 1,
                userInfo: [NSLocalizedDescriptionKey:
                    "bar-kit's shared install script is missing at \(sharedScriptSource.path); "
                    + "run `swift package resolve` first"]
            )
        }
        try copyScript(
            from: sharedScriptSource,
            to: checkout.appendingPathComponent(
                ".build/checkouts/bar-kit/scripts/install-bar.sh"
            )
        )

        // Swift, as far as install can tell: `package resolve` changes nothing (the
        // checkout above already holds bar-kit), and a release build leaves each
        // product where its --scratch-path says. SWIFT_PRODUCT is what the built
        // binaries say, so a test can ask for a new build; SWIFT_BUILD_FAILS makes a
        // Mac that cannot build.
        try writeStandIn(
            at: bin.appendingPathComponent("swift"),
            """
            printf '%s\\n' "$*" >> "\(logs.appendingPathComponent("swift").path)"
            [ -z "${SWIFT_BUILD_FAILS:-}" ] || exit 1
            scratchPath=
            previousArgument=
            for argument in "$@"; do
            \tcase $previousArgument in --scratch-path) scratchPath=$argument ;; esac
            \tpreviousArgument=$argument
            done
            [ -n "$scratchPath" ] || exit 0
            mkdir -p "$scratchPath/release"
            for product in \(appName) \(commandName); do
            \tprintf '#!/bin/sh\\nexit 0\\n# %s %s\\n' "$product" "${SWIFT_PRODUCT:-first}" > "$scratchPath/release/$product"
            \tchmod +x "$scratchPath/release/$product"
            done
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
        // is booted out, so a print says whether a label is loaded, and bootstrapping
        // a job that is still loaded fails with 5, as real launchctl does. The log is
        // what install asked; the state file is what the Mac has loaded.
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
            \tif grep -qxF "$label" "$loaded"; then exit 5; fi
            \tprintf '%s\\n' "$label" >> "$loaded"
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
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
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

    var app: URL { home.appendingPathComponent("Applications/\(appName).app") }
    var binary: URL { app.appendingPathComponent("Contents/MacOS/\(appName)") }
    var jobPath: URL { home.appendingPathComponent("Library/LaunchAgents/\(label).plist") }
    var installedCommand: URL { home.appendingPathComponent(".local/bin/\(commandName)") }

    /// The launchd domain the login job lives in: this user's GUI session.
    var launchdDomain: String { "gui/\(getuid())" }

    /// The labels the stand-in launchd has loaded.
    var loadedLabels: [String] {
        let text = (try? read(home.appendingPathComponent(loadedJobsFileName))) ?? ""
        return text.split(separator: "\n").map(String.init)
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
    /// bundle id and no Dock icon, so the menu bar item is the app.
    func testFreshInstallWritesTheAppWithTheBundleIdAndNoDockIcon() throws {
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
        XCTAssertTrue(
            info.contains("<key>LSUIElement</key><true/>"),
            "no Dock icon: the menu bar item is the app"
        )
    }

    /// A Mac with no earlier install gets a login job carrying the memory-bar
    /// label, running the installed app.
    func testFreshInstallWritesALoginJobThatRunsTheApp() throws {
        let result = try mac.install()

        XCTAssertEqual(result.status, 0, result.output)
        let job = try mac.read(mac.jobPath)
        XCTAssertTrue(
            job.contains("<key>Label</key><string>\(label)</string>"),
            "the login job carries the bundle id as its label"
        )
        XCTAssertTrue(
            job.contains("<string>\(mac.binary.path)</string>"),
            "and the login job runs the installed app"
        )
    }

    /// A Mac with no earlier install gets the built memory-bar-snapshot command
    /// in ~/.local/bin, where the Factory's status page looks for it.
    func testFreshInstallPutsTheMemoryBarSnapshotCommandInLocalBin() throws {
        let result = try mac.install()

        XCTAssertEqual(result.status, 0, result.output)
        XCTAssertTrue(
            FileManager.default.isExecutableFile(atPath: mac.installedCommand.path),
            "\(commandName) is in ~/.local/bin"
        )
        XCTAssertTrue(
            try mac.read(mac.installedCommand).contains("# \(commandName) first"),
            "and it is the built command"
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

    /// Running install again when nothing changed changes nothing: the same job,
    /// the same installed binary and command, no new signing, and the running job
    /// is not stopped or started again.
    func testSecondInstallOfAnUnchangedBuildChangesNothingAndDoesNotRestartTheJob() throws {
        XCTAssertEqual(try mac.install().status, 0)
        let jobAfterFirst = try mac.read(mac.jobPath)
        let binaryAfterFirst = try mac.read(mac.binary)
        let commandAfterFirst = try mac.read(mac.installedCommand)
        let bootoutCalls = try mac.launchctlCalls("bootout")
        let bootstrapCalls = try mac.launchctlCalls("bootstrap")
        let signCalls = try mac.calls("codesign")

        let second = try mac.install()

        XCTAssertEqual(second.status, 0, second.output)
        XCTAssertEqual(try mac.read(mac.jobPath), jobAfterFirst, "the second install writes the same job")
        XCTAssertEqual(try mac.read(mac.binary), binaryAfterFirst, "and leaves the installed binary alone")
        XCTAssertEqual(
            try mac.read(mac.installedCommand), commandAfterFirst,
            "and leaves the installed command alone"
        )
        XCTAssertEqual(try mac.calls("codesign"), signCalls, "and the app is not signed again")
        XCTAssertEqual(try mac.launchctlCalls("bootout"), bootoutCalls, "and no job is stopped")
        XCTAssertEqual(try mac.launchctlCalls("bootstrap"), bootstrapCalls, "and no job is loaded again")
        XCTAssertEqual(mac.loadedLabels, [label], "the job stays loaded, running")
    }

    /// A Mac that cannot build keeps what it has: a failed build installs no app,
    /// no login job and no command, and asks launchd for nothing.
    func testABuildThatFailsInstallsNothing() throws {
        let result = try mac.installWithFailingBuild()

        XCTAssertNotEqual(result.status, 0, result.output)
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: mac.binary.path),
            "no app binary is installed"
        )
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: mac.jobPath.path),
            "no login job is written"
        )
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: mac.installedCommand.path),
            "no \(commandName) is installed"
        )
        XCTAssertTrue(
            try mac.launchctlCalls("bootstrap").isEmpty,
            "and no job is loaded"
        )
    }
}
