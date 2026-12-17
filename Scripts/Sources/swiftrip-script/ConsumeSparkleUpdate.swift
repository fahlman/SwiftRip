import Foundation
import SwiftRipScriptsCore

/// Moves SwiftRip to the latest stable Sparkle release, validates it, bumps
/// the app version, and pushes a release tag for the release workflow.
struct ConsumeSparkleUpdate {
    static let usage = """
    Usage: Scripts/swiftrip-script consume-sparkle-update [options]

    Update SwiftRip to the latest stable Sparkle release, validate it, bump the
    app version, and push a release tag for the GitHub release workflow.

    With no Sparkle version supplied, the latest stable release is read from the
    official sparkle-project/Sparkle GitHub repository. The tag commit is resolved
    again from that repository before it is consumed.

    Options:
      --sparkle-version VERSION   Sparkle release version to consume.
      --sparkle-tag TAG           Exact Sparkle source tag; defaults to VERSION.
      --sparkle-commit SHA        Expected full commit SHA for the source tag.
      --release-version VERSION   SwiftRip version; defaults to the next release.
      --skip-tests                Skip the Xcode analyze/test pass.
      --dry-run                   Update and validate without committing or pushing.
    """

    static let sparkleRepositoryURL = "https://github.com/sparkle-project/Sparkle.git"

    struct Options {
        var sparkleVersion: String?
        var sparkleTag: String?
        var sparkleCommit: String?
        var releaseVersion: String?
        var skipTests = ["1", "true"].contains(environmentValue("SWIFTRIP_SKIP_RELEASE_TESTS") ?? "0")
        var dryRun = false

        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--sparkle-version": options.sparkleVersion = try arguments.value(for: argument)
                case "--sparkle-tag": options.sparkleTag = try arguments.value(for: argument)
                case "--sparkle-commit": options.sparkleCommit = try arguments.value(for: argument)
                case "--release-version": options.releaseVersion = try arguments.value(for: argument)
                case "--skip-tests": options.skipTests = true
                case "--dry-run": options.dryRun = true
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
    let repository: Repository
    let targetBranch = environmentValue("SWIFTRIP_RELEASE_BRANCH") ?? "main"

    func run() async throws {
        if !(try repository.gitOutput(["status", "--porcelain"]).isEmpty) {
            let status = (try? repository.gitOutput(["status", "--short"])) ?? ""
            throw ScriptFailure("ERROR: SwiftRip working tree must be clean before a Sparkle update.\n\(status)")
        }

        let current = try PackageResolved.sparklePin(in: repository.packageResolved.readText())
        guard let currentVersion = DottedVersion(current.version), currentVersion.components.count == 3 else {
            throw ScriptFailure("ERROR: Current Sparkle version is invalid: \(current.version)")
        }

        var tag = options.sparkleTag
        var versionText = options.sparkleVersion
        if versionText == nil {
            let latestTag = try await latestSparkleTag()
            tag = latestTag
            versionText = latestTag.hasPrefix("v") ? String(latestTag.dropFirst()) : latestTag
        } else if let given = versionText, given.hasPrefix("v") {
            versionText = String(given.dropFirst())
        }
        guard let versionText, let version = DottedVersion(versionText), version.components.count == 3 else {
            throw ScriptFailure.usage("ERROR: Invalid Sparkle version: \(versionText ?? "")")
        }
        let sparkleTag = tag ?? versionText

        let commit = try officialCommit(forTag: sparkleTag)
        if let expected = options.sparkleCommit, expected != commit {
            throw ScriptFailure("ERROR: Sparkle commit does not match the official tag.\nExpected: \(expected)\nOfficial: \(commit)")
        }

        say("Current Sparkle:  \(current.version) (\(current.revision))")
        say("Latest Sparkle:  \(versionText) (\(commit))")

        if !(version > currentVersion) {
            if version == currentVersion, commit != current.revision {
                throw ScriptFailure("ERROR: Sparkle release tag \(versionText) moved to a different commit.")
            }
            say("Sparkle is already up to date.")
            return
        }

        var projectText = try repository.projectFile.readText()
        guard let marketing = ProjectFile.setting("MARKETING_VERSION", in: projectText).flatMap(DottedVersion.init) else {
            throw ScriptFailure("ERROR: Could not read MARKETING_VERSION.")
        }
        let releaseVersion: DottedVersion
        if let given = options.releaseVersion {
            guard let parsed = DottedVersion(given) else {
                throw ScriptFailure.usage("ERROR: Invalid SwiftRip release version: \(given)")
            }
            releaseVersion = parsed
        } else {
            releaseVersion = marketing.nextSparkleRelease
        }
        guard releaseVersion.isAppVersion else {
            throw ScriptFailure.usage("ERROR: Invalid SwiftRip release version: \(releaseVersion)")
        }
        guard let currentBuild = ProjectFile.setting("CURRENT_PROJECT_VERSION", in: projectText).flatMap({ Int($0) }) else {
            throw ScriptFailure("ERROR: Current project version is not numeric.")
        }
        let nextBuild = currentBuild + 1
        let releaseTag = "v\(releaseVersion)"

        if Tool.succeeds("git", ["-C", repository.root.path, "ls-remote", "--exit-code", "--tags", "origin", "refs/tags/\(releaseTag)"]) {
            throw ScriptFailure("ERROR: SwiftRip release tag already exists remotely: \(releaseTag)")
        }

        let resolved = try PackageResolved.settingSparklePin(
            .init(revision: commit, version: versionText),
            in: repository.packageResolved.readText()
        )
        try repository.packageResolved.writeText(resolved)

        // A new Sparkle major version needs the package requirement raised too.
        if let minimum = ProjectFile.sparkleMinimumVersion(in: projectText).flatMap(DottedVersion.init),
           version.components[0] > minimum.components[0] {
            projectText = try ProjectFile.settingSparkleMinimumVersion(version, in: projectText)
            say("Updated the Sparkle package requirement for major version \(version.components[0]).")
        }
        projectText = try ProjectFile.settingVersions(marketing: releaseVersion, project: nextBuild, in: projectText)
        try repository.projectFile.writeText(projectText)

        let notes = repository.releaseNotesDirectory.appending(path: "\(releaseTag).md")
        if notes.exists {
            throw ScriptFailure("ERROR: Release notes already exist: \(notes.path)")
        }
        try FileManager.default.createDirectory(at: repository.releaseNotesDirectory, withIntermediateDirectories: true)
        try notes.writeText(ReleaseNotes.sparkleUpdate(
            appVersion: releaseVersion, sparkleVersion: versionText, sparkleTag: sparkleTag, sparkleCommit: commit, build: nextBuild
        ))

        // Refresh the bundled notice before validation and tests, so a dry run
        // and the tests both see the exact bytes that would be committed.
        try await refreshSparkleLicense(commit: commit)
        try requirePinMatchesNotice(commit)

        say("Validating SwiftRip Sparkle update...")
        try RepositoryValidation.run(repository)
        if !options.skipTests {
            try FastCheck.run(repository)
        }

        // Xcode may re-resolve Package.resolved during analyze or test; both
        // the dry run and the live update must end with the pin still
        // matching the notice.
        try requirePinMatchesNotice(commit)

        if options.dryRun {
            say("Dry run complete; no commit or release tag was created.")
            return
        }

        try repository.git(["add",
            "SwiftRip.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved",
            "SwiftRip.xcodeproj/project.pbxproj",
            repository.sparkleLicense.path,
            notes.path])
        try repository.git(["config", "user.name", "SwiftRip Sparkle release automation"])
        try repository.git(["config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com"])
        try repository.git(["commit", "-m", "Update Sparkle to \(versionText)"])
        try repository.git(["push", "origin", "HEAD:\(targetBranch)"])
        try repository.git(["tag", "-a", releaseTag, "-m", "SwiftRip \(releaseVersion)"])
        try repository.git(["push", "origin", releaseTag])

        say("SwiftRip Sparkle update committed and release tag pushed: \(releaseTag)")
    }

    private func githubHeaders() -> [String: String] {
        var headers = ["Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"]
        if let token = environmentValue("GITHUB_TOKEN") {
            headers["Authorization"] = "Bearer \(token)"
        }
        return headers
    }

    private func latestSparkleTag() async throws -> String {
        struct Release: Decodable { var tag_name: String }
        let data = try await download(URL(string: "https://api.github.com/repos/sparkle-project/Sparkle/releases/latest")!, headers: githubHeaders())
        return try JSONDecoder().decode(Release.self, from: data).tag_name
    }

    /// The commit a tag names in the official repository, peeling annotated tags.
    private func officialCommit(forTag tag: String) throws -> String {
        let environment = ["GIT_TERMINAL_PROMPT": "0"]
        for ref in ["refs/tags/\(tag)^{}", "refs/tags/\(tag)"] {
            let output = try Tool.output("git", ["ls-remote", "--tags", Self.sparkleRepositoryURL, ref], environment: environment)
            if let commit = output.split(separator: "\n").first?.split(separator: "\t").first.map(String.init), !commit.isEmpty {
                guard isFullCommitSHA(commit) else { break }
                return commit
            }
        }
        throw ScriptFailure("ERROR: Could not resolve Sparkle tag \(tag) from the official repository.")
    }

    /// Takes Sparkle's license verbatim from the commit being pinned. A failed
    /// or empty download leaves the current notice untouched.
    private func refreshSparkleLicense(commit: String) async throws {
        let url = URL(string: "https://raw.githubusercontent.com/sparkle-project/Sparkle/\(commit)/LICENSE")!
        let data: Data
        do {
            data = try await download(url)
        } catch {
            throw ScriptFailure("ERROR: Could not fetch a non-empty Sparkle LICENSE for \(commit).")
        }
        guard !data.isEmpty else {
            throw ScriptFailure("ERROR: Could not fetch a non-empty Sparkle LICENSE for \(commit).")
        }
        try data.write(to: repository.sparkleLicense, options: .atomic)
    }

    /// The resolved pin must still be the commit the notice came from.
    private func requirePinMatchesNotice(_ noticeCommit: String) throws {
        let pinned = try PackageResolved.sparklePin(in: repository.packageResolved.readText()).revision
        if pinned != noticeCommit {
            throw ScriptFailure("ERROR: Sparkle pin \(pinned) does not match the notice source \(noticeCommit).")
        }
    }
}
