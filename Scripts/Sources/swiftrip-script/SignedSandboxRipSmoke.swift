import Foundation
import SwiftRipScriptsCore

/// Preflight for a signed app before Ryan's manual DVD rip: signatures,
/// sandbox entitlements and bundled tool linkage.
struct SignedSandboxRipSmoke {
    static let usage = """
    Usage: Scripts/swiftrip-script signed-sandbox-rip-smoke --app PATH [--dvd PATH] [--output-dir PATH]

    Checks that a signed SwiftRip.app has the expected sandbox entitlements and
    bundled executable signatures before a real manual DVD smoke test.

    Options:
      --app PATH          Signed SwiftRip.app to verify.
      --dvd PATH          Optional mounted DVD/folder expected to contain VIDEO_TS.
      --output-dir PATH   Optional output directory to use during the manual test.
      -h, --help          Show this help.
    """

    struct Options {
        var app: URL?
        var dvd: URL?
        var outputDirectory: URL?

        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--app": options.app = URL(fileURLWithPath: try arguments.value(for: argument))
                case "--dvd": options.dvd = URL(fileURLWithPath: try arguments.value(for: argument))
                case "--output-dir": options.outputDirectory = URL(fileURLWithPath: try arguments.value(for: argument))
                case "-h", "--help":
                    print(usage)
                    return nil
                default: try OptionParsing.unknown(argument, usage: usage)
                }
            }
            return options
        }
    }

    let options: Options

    func run() throws {
        guard let app = options.app else {
            throw ScriptFailure("ERROR: Missing required value: --app")
        }
        guard app.isDirectory else {
            throw ScriptFailure("ERROR: App bundle not found:\n\(app.path)")
        }
        guard let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist")),
              let executableName = info["CFBundleExecutable"] as? String else {
            throw ScriptFailure("ERROR: Could not read \(app.path)/Contents/Info.plist")
        }
        let executable = app.appending(path: "Contents/MacOS/\(executableName)")
        let handBrake = app.appending(path: "Contents/MacOS/HandBrakeCLI")
        let libdvdcss = app.appending(path: "Contents/Frameworks/libdvdcss.2.dylib")

        for binary in [executable, handBrake] where !FileManager.default.isExecutableFile(atPath: binary.path) {
            throw ScriptFailure("ERROR: Missing executable: \(binary.path)")
        }
        if !libdvdcss.exists {
            throw ScriptFailure("ERROR: Missing bundled libdvdcss: \(libdvdcss.path)")
        }
        if let dvd = options.dvd, !dvd.appending(path: "VIDEO_TS").isDirectory {
            throw ScriptFailure("ERROR: DVD path does not contain VIDEO_TS:\n\(dvd.path)")
        }
        if let output = options.outputDirectory, !output.isDirectory {
            throw ScriptFailure("ERROR: Output directory does not exist:\n\(output.path)")
        }

        say("SwiftRip signed sandbox smoke check")
        say("App:        \(app.path)")
        say("Executable: \(executable.path)")
        say("DVD:        \(options.dvd?.path ?? "not supplied")")
        say("Output dir: \(options.outputDirectory?.path ?? "not supplied")")

        say()
        say("Verifying app signature...")
        try BinaryChecks.verifySignature(app, deep: true)

        say()
        say("Checking app entitlements...")
        let entitlements = try Entitlements.of(app: app)
        try entitlements.requirePresent([
            "com.apple.security.app-sandbox",
            "com.apple.security.files.user-selected.read-write",
            "com.apple.security.files.bookmarks.app-scope"
        ])
        if entitlements.contains("com.apple.security.files.movies.read-write") {
            throw ScriptFailure("ERROR: App still has broad Movies entitlement.")
        }

        say()
        say("Verifying bundled executable signatures...")
        try BinaryChecks.verifySignature(handBrake)
        try BinaryChecks.verifySignature(libdvdcss)

        say()
        say("Checking bundled executable linkage...")
        for binary in [executable, handBrake, libdvdcss] {
            try Tool.run("/usr/bin/file", [binary.path])
        }
        try BinaryChecks.requireNoPackageManagerLinks(handBrake, label: "HandBrakeCLI")
        try BinaryChecks.requireNoPackageManagerLinks(libdvdcss, label: "libdvdcss")

        say()
        say("Preflight passed.")
        say("Manual signed/sandboxed rip test:")
        say("1. Launch the app with: open -n '\(app.path.replacingOccurrences(of: "'", with: "'\\''"))'")
        if let dvd = options.dvd {
            say("2. Choose DVD path: \(dvd.path)")
        } else {
            say("2. Choose a real mounted DVD or DVD folder that contains VIDEO_TS.")
        }
        if let output = options.outputDirectory {
            say("3. Choose output folder: \(output.path)")
        } else {
            say("3. Choose an output folder through the app so macOS grants sandbox access.")
        }
        say("4. Run one short rip and confirm the movie file is created on the first attempt.")
    }
}
