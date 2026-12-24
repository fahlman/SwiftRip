import Foundation
import SwiftRipScriptsCore

/// Moves SwiftRip to the latest stable Sparkle release and opens a pull request with
/// the result.
struct ConsumeSparkleUpdate {
    static let usage = """
    Usage: Scripts/swiftrip-script consume-sparkle-update [options]

    Update SwiftRip to the latest stable Sparkle release and open a pull request,
    whose CI run tests it. It changes no version number and releases nothing.

    With no Sparkle version supplied, the latest stable release is read from the
    official sparkle-project/Sparkle GitHub repository. The tag commit is resolved
    again from that repository before it is consumed.

    Options:
      --sparkle-version VERSION   Sparkle release version to consume.
      --sparkle-tag TAG           Exact Sparkle source tag; defaults to VERSION.
      --sparkle-commit SHA        Expected full commit SHA for the source tag.
      --dry-run                   Update and validate without committing or pushing.
    """

    static let sparkleRepositoryURL = "https://github.com/sparkle-project/Sparkle.git"

    struct Options {
        var sparkleVersion: String?
        var sparkleTag: String?
        var sparkleCommit: String?
        var dryRun = false

        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--sparkle-version": options.sparkleVersion = try arguments.value(for: argument)
                case "--sparkle-tag": options.sparkleTag = try arguments.value(for: argument)
                case "--sparkle-commit": options.sparkleCommit = try arguments.value(for: argument)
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

    func run() async throws {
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

        guard let checkout = try UpdateCheckout(
            repository, name: "sparkle-\(versionText)", isDryRun: options.dryRun
        ) else { return }

        let resolved = try PackageResolved.settingSparklePin(
            .init(revision: commit, version: versionText),
            in: repository.packageResolved.readText()
        )
        try repository.packageResolved.writeText(resolved)

        // A new Sparkle major version needs the package requirement raised too.
        let projectText = try repository.projectFile.readText()
        if let minimum = ProjectFile.sparkleMinimumVersion(in: projectText).flatMap(DottedVersion.init),
           version.components[0] > minimum.components[0] {
            try repository.projectFile.writeText(ProjectFile.settingSparkleMinimumVersion(version, in: projectText))
            say("Updated the Sparkle package requirement for major version \(version.components[0]).")
        }

        try await refreshSparkleLicense(commit: commit)

        say("Validating SwiftRip Sparkle update...")
        try RepositoryValidation.run(repository)

        try checkout.propose(
            files: [repository.packageResolved, repository.projectFile, repository.sparkleLicense],
            title: "Update Sparkle to \(versionText)",
            description: """
            Updates Sparkle to its latest stable release.

            - Sparkle: \(versionText)
            - Sparkle source tag: \(sparkleTag)
            - Sparkle source commit: \(commit)

            Its license notice is from the same commit.
            """,
            author: "SwiftRip Sparkle update"
        )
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
        guard let commit = try Repository.commit(of: "refs/tags/\(tag)", at: Self.sparkleRepositoryURL),
              isFullCommitSHA(commit) else {
            throw ScriptFailure("ERROR: Could not resolve Sparkle tag \(tag) from the official repository.")
        }
        return commit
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
}
