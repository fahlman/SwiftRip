import Foundation
import SwiftRipScriptsCore

/// Consumes an exact SwiftRip-Tools package, records its provenance, bumps
/// the app version, and pushes a release tag for the release workflow.
struct ConsumeToolsUpdate {
    static let usage = """
    Usage: Scripts/swiftrip-script consume-tools-update [options]

    Consume an exact SwiftRip-Tools update, bump SwiftRip's version, commit the
    new provenance, and push a version tag for the GitHub release workflow.

    Options:
      --tools-repository REPOSITORY  SwiftRip-Tools repository, owner/name.
      --tools-revision SHA            Exact SwiftRip-Tools commit to consume.
      --package-version VERSION       Published package set version.
      --handbrake-version VERSION     HandBrake version in the package.
      --handbrake-source-tag TAG      Exact SwiftRip-HandBrake source tag.
      --handbrake-source-commit SHA   Exact SwiftRip-HandBrake source commit.
      --libdvdcss-version VERSION     libdvdcss version in the package.
      --libdvdcss-source-tag TAG      Exact SwiftRip-libdvdcss source tag.
      --libdvdcss-source-commit SHA   Exact SwiftRip-libdvdcss source commit.
      --release-version VERSION       App version; defaults to the next patch version.
    """

    struct Options {
        var toolsRepository = environmentValue("SWIFTRIP_TOOLS_REPOSITORY") ?? "fahlman/SwiftRip-Tools"
        var values: [String: String] = [:]
        var releaseVersion: String?

        static let requiredOptions = [
            "--tools-revision", "--package-version",
            "--handbrake-version", "--handbrake-source-tag", "--handbrake-source-commit",
            "--libdvdcss-version", "--libdvdcss-source-tag", "--libdvdcss-source-commit"
        ]

        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--tools-repository": options.toolsRepository = try arguments.value(for: argument)
                case "--release-version": options.releaseVersion = try arguments.value(for: argument)
                case let option where requiredOptions.contains(option):
                    options.values[option] = try arguments.value(for: option)
                case "-h", "--help":
                    print(usage)
                    return nil
                default: try OptionParsing.unknown(argument, usage: usage)
                }
            }
            for option in requiredOptions where (options.values[option] ?? "").isEmpty {
                throw ScriptFailure.usage("ERROR: Missing required value: \(option)")
            }
            return options
        }

        var update: ReleaseNotes.ToolsUpdate {
            ReleaseNotes.ToolsUpdate(
                handBrakeVersion: values["--handbrake-version"]!,
                libdvdcssVersion: values["--libdvdcss-version"]!,
                packageVersion: values["--package-version"]!,
                toolsRevision: values["--tools-revision"]!,
                handBrakeSourceTag: values["--handbrake-source-tag"]!,
                handBrakeSourceCommit: values["--handbrake-source-commit"]!,
                libdvdcssSourceTag: values["--libdvdcss-source-tag"]!,
                libdvdcssSourceCommit: values["--libdvdcss-source-commit"]!
            )
        }
    }

    let options: Options
    let repository: Repository
    let targetBranch = environmentValue("SWIFTRIP_RELEASE_BRANCH") ?? "main"

    func run() async throws {
        let update = options.update
        guard isFullCommitSHA(update.toolsRevision) else {
            throw ScriptFailure.usage("ERROR: SwiftRip-Tools revision must be a full 40-character SHA.")
        }
        for commit in [update.handBrakeSourceCommit, update.libdvdcssSourceCommit] where !isFullCommitSHA(commit) {
            throw ScriptFailure.usage("ERROR: Source commit must be a full 40-character SHA: \(commit)")
        }

        let manifestURL = URL(string: "https://raw.githubusercontent.com/\(options.toolsRepository)/\(update.toolsRevision)/Manifest/swiftrip-tools.json")!
        let manifest = try await download(manifestURL)
        let manifestVersion = try packageVersion(in: manifest, name: "swiftrip-tools.json")
        if manifestVersion != update.packageVersion {
            throw ScriptFailure("ERROR: swiftrip-tools.json does not contain package version \(update.packageVersion):\n\(manifestVersion)")
        }
        let currentVersion = try packageVersion(in: Data(contentsOf: repository.toolsManifest), name: "the current manifest")
        if currentVersion == update.packageVersion {
            say("SwiftRip already consumes \(update.packageVersion); nothing to do.")
            return
        }

        // Check every document edit before writing any of them.
        var notices = ProvenanceDocuments.settingSourceTags(
            handBrake: update.handBrakeSourceTag, libdvdcss: update.libdvdcssSourceTag,
            in: try repository.thirdPartyNotices.readText()
        )
        notices = try ProvenanceDocuments.settingTargetVersion(update.handBrakeVersion, heading: "HandBrake / HandBrakeCLI", in: notices)
        notices = try ProvenanceDocuments.settingTargetVersion(update.libdvdcssVersion, heading: "libdvdcss", in: notices)
        var offer = ProvenanceDocuments.settingSourceTags(
            handBrake: update.handBrakeSourceTag, libdvdcss: update.libdvdcssSourceTag,
            in: try repository.sourceOffer.readText()
        )
        offer = try ProvenanceDocuments.settingToolsRevision(update.toolsRevision, repository: options.toolsRepository, in: offer)

        var projectText = try repository.projectFile.readText()
        guard let marketing = ProjectFile.setting("MARKETING_VERSION", in: projectText).flatMap(DottedVersion.init) else {
            throw ScriptFailure("ERROR: Could not read MARKETING_VERSION.")
        }
        let releaseVersion: DottedVersion
        if let given = options.releaseVersion {
            guard let parsed = DottedVersion(given), parsed.isAppVersion else {
                throw ScriptFailure.usage("ERROR: Invalid SwiftRip release version: \(given)")
            }
            releaseVersion = parsed
        } else {
            releaseVersion = marketing.nextToolsRelease
        }
        guard let currentBuild = ProjectFile.setting("CURRENT_PROJECT_VERSION", in: projectText).flatMap({ Int($0) }) else {
            throw ScriptFailure("ERROR: Current project version is not numeric.")
        }
        projectText = try ProjectFile.settingVersions(marketing: releaseVersion, project: currentBuild + 1, in: projectText)

        try manifest.write(to: repository.toolsManifest)
        try repository.thirdPartyNotices.writeText(notices)
        try repository.sourceOffer.writeText(offer)
        try repository.projectFile.writeText(projectText)

        let releaseTag = "v\(releaseVersion)"
        let notes = repository.releaseNotesDirectory.appending(path: "\(releaseTag).md")
        try FileManager.default.createDirectory(at: repository.releaseNotesDirectory, withIntermediateDirectories: true)
        try notes.writeText(ReleaseNotes.toolsUpdate(appVersion: releaseVersion, update))

        say("Validating SwiftRip update before committing...")
        try RepositoryValidation.run(repository)

        if Tool.succeeds("git", ["-C", repository.root.path, "rev-parse", "--verify", "refs/tags/\(releaseTag)"]) {
            throw ScriptFailure("ERROR: SwiftRip release tag already exists: \(releaseTag)")
        }

        try repository.git(["add",
            "SwiftRip-Tools/Manifest/swiftrip-tools.json",
            "SwiftRip.xcodeproj/project.pbxproj",
            "THIRD_PARTY_NOTICES.md",
            "SOURCE_OFFER.md",
            notes.path])
        try repository.git(["config", "user.name", "SwiftRip release automation"])
        try repository.git(["config", "user.email", "41898282+github-actions[bot]@users.noreply.github.com"])
        try repository.git(["commit", "-m", "Update bundled tools to HandBrake \(update.handBrakeVersion) and libdvdcss \(update.libdvdcssVersion)"])
        try repository.git(["push", "origin", "HEAD:\(targetBranch)"])
        try repository.git(["tag", "-a", releaseTag, "-m", "SwiftRip \(releaseVersion)"])
        try repository.git(["push", "origin", releaseTag])

        say("SwiftRip update committed and release tag pushed: \(releaseTag)")
    }

    private func packageVersion(in manifest: Data, name: String) throws -> String {
        guard let object = try? JSONSerialization.jsonObject(with: manifest) as? [String: Any],
              let version = object["version"] as? String else {
            throw ScriptFailure("ERROR: \(name) is not a valid SwiftRip-Tools manifest.")
        }
        return version
    }
}
