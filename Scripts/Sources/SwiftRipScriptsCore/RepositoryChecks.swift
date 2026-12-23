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
        try repository.git(["diff", "--check"])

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

/// The fast check: analyze and unit-test the app with the bundled tools,
/// falling back to a reduced run if they can't be fetched, as CI does.
public enum FastCheck {
    public static func run(_ repository: Repository) throws {
        let toolsAvailable = Tool.succeedsShowingOutput(repository.fetchToolsScript.path, [])
        if !toolsAvailable {
            FileHandle.standardError.write(Data("Bundled tools could not be fetched; running tests with tool checks skipped.\n".utf8))
        }
        let skipTools = toolsAvailable ? [:] : ["SWIFTRIP_SKIP_BUNDLED_TOOLS": "1"]
        let common = ["-project", repository.project.path, "-scheme", "SwiftRip", "-destination", "platform=macOS", "CODE_SIGNING_ALLOWED=NO"]

        try Tool.run("/usr/bin/xcodebuild", ["analyze"] + common, environment: skipTools)
        var testArguments = ["test"] + common + ["-only-testing:SwiftRipTests"]
        if !toolsAvailable {
            testArguments.append("-skip-testing:SwiftRipTests/BundleIntegrityTests")
        }
        try Tool.run(
            "/usr/bin/xcodebuild",
            testArguments,
            environment: skipTools.merging(["SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT": "1"]) { _, new in new }
        )
    }
}

extension Tool {
    /// Runs a tool with its output shown and reports whether it succeeded.
    static func succeedsShowingOutput(_ executable: String, _ arguments: [String]) -> Bool {
        (try? run(executable, arguments)) != nil
    }
}
