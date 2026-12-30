import Foundation

/// The repository validation CI and the release jobs run first.
public enum RepositoryValidation {
    /// Generated or vendored folders that must never be committed.
    static let generatedPaths = [
        ".release",
        "SwiftRip-Tools/Build",
        "SwiftRip-Tools/Source",
        "SwiftRip-Tools/Artifacts",
        "SwiftRip-Tools/Packages",
        "SwiftRip-Tools/.DS_Store"
    ]

    /// The shell scripts that remain, each saying why it isn't Swift.
    static let shellScriptPatterns = [
        "Scripts/swiftrip-script",
        "Scripts/*.zsh",
        "SwiftRip-Tools/Scripts/*.zsh",
        "SwiftRip-Tools/Scripts/**/*.zsh"
    ]

    static let jsonPatterns = [
        "SwiftRip-Tools/Manifest/*.json",
        "SwiftRip/Resources/Presets/*.json"
    ]

    public static func run(_ repository: Repository) throws {
        say("Checking whitespace...")
        // Against an empty tree: CI's checkout has no changes, so a plain check sees nothing.
        let emptyTree = try repository.gitOutput(["hash-object", "-t", "tree", "/dev/null"])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        try repository.git(["diff", "--check", emptyTree])

        say("Checking generated artifacts are not tracked...")
        let tracked = try repository.gitOutput(["ls-files", "--"] + generatedPaths)
        if !tracked.isEmpty {
            throw ScriptFailure("ERROR: Generated/vendor/build artifacts are tracked:\n\(tracked)")
        }

        say("Checking shell script syntax...")
        for script in try trackedFiles(shellScriptPatterns, in: repository) {
            try Tool.run("/bin/zsh", ["-n", script.path])
        }

        say("Checking JSON manifests...")
        for manifest in try trackedFiles(jsonPatterns, in: repository) {
            do {
                _ = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest))
            } catch {
                throw ScriptFailure("ERROR: Invalid JSON: \(manifest.path)")
            }
        }

        say("Repository validation passed.")
    }

    static func trackedFiles(_ patterns: [String], in repository: Repository) throws -> [URL] {
        try repository.gitOutput(["ls-files", "--"] + patterns)
            .split(separator: "\n")
            .map { repository.path(String($0)) }
            .filter(\.exists)
    }
}

/// The fast check: analyze and unit-test the app with the bundled tools, and compile its
/// screen tests. This is the only place that says how, for CI and people alike.
public enum FastCheck {
    /// If the bundled tools can't be downloaded, runs without them and says so.
    public static func run(_ repository: Repository, derivedDataPath: String? = nil) async throws {
        say("Fetching bundled tools...")
        let hasTools = try fetchTools(with: repository.fetchToolsScript)
        say(hasTools ? "Bundled tools fetched." : "Bundled tools could not be downloaded. Continuing without them.")

        let pin = try PackageResolved.sparklePin(in: repository.packageResolved.readText())
        for step in steps(project: repository.project.path, hasTools: hasTools, derivedDataPath: derivedDataPath) {
            try Tool.run("/usr/bin/xcodebuild", step.arguments, environment: step.environment)
        }

        // Xcode picks another Sparkle if it can't use the pinned one, and says nothing. These
        // checks would then be about a Sparkle that SwiftRip doesn't ship.
        let used = try PackageResolved.sparklePin(in: repository.packageResolved.readText())
        if used != pin {
            throw ScriptFailure("ERROR: Xcode used Sparkle \(used.version) (\(used.revision)) instead of the pinned \(pin.version) (\(pin.revision)).")
        }

        say("Checking Sparkle's license...")
        try await SparkleLicense.check(repository.sparkleLicense, for: pin)

        say(hasTools
            ? "Fast check passed, with the bundled tools."
            : "Fast check passed WITHOUT the bundled tools. BundleIntegrityTests did not run.")
    }

    /// How the fetch script exits when it can't download the package. Any other failure
    /// means that a package is there but can't be trusted or used, so it stops the check.
    static let packageUnavailableStatus: Int32 = 69

    static func fetchTools(with script: URL) throws -> Bool {
        do {
            try Tool.run(script.path, [])
            return true
        } catch let failure as ScriptFailure where failure.exitCode == packageUnavailableStatus {
            return false
        }
    }

    struct Step: Equatable {
        var arguments: [String]
        var environment: [String: String]
    }

    static func steps(project: String, hasTools: Bool, derivedDataPath: String?) -> [Step] {
        var common = ["-project", project, "-destination", "platform=macOS"]
        if let derivedDataPath {
            common += ["-derivedDataPath", derivedDataPath]
        }
        common.append("CODE_SIGNING_ALLOWED=NO")
        let app = ["-scheme", "SwiftRip"] + common
        // Running these takes over the screen, so a scheme of their own keeps them apart.
        let screenTests = ["-scheme", "SwiftRipUITests"] + common
        let environment = hasTools ? [:] : ["SWIFTRIP_SKIP_BUNDLED_TOOLS": "1"]

        return [
            Step(arguments: ["analyze"] + app, environment: environment),
            Step(
                arguments: ["test"] + app + ["-only-testing:SwiftRipTests"]
                    + (hasTools ? [] : ["-skip-testing:SwiftRipTests/BundleIntegrityTests"]),
                environment: environment
            ),
            Step(arguments: ["build-for-testing"] + screenTests, environment: environment)
        ]
    }
}
