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

        let toolsFiles = URL(string: "https://raw.githubusercontent.com/\(options.toolsRepository)/\(update.toolsRevision)/")!
        let manifest = try await download(toolsFiles.appending(path: "Manifest/swiftrip-tools.json"))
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
        let libraryLicenses = try await download(toolsFiles.appending(path: "LIBRARY_LICENSES.md"))
        try ProvenanceDocuments.requireLibraryLicenses(
            String(decoding: libraryLicenses, as: UTF8.self), madeFrom: update.handBrakeSourceCommit
        )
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
        let release = try ReleaseVersion(after: projectText, requested: options.releaseVersion, next: \.nextToolsRelease)
        let checkout = try ReleaseCheckout(repository, release: release, branch: targetBranch)
        projectText = try ProjectFile.settingVersions(marketing: release.version, project: release.build, in: projectText)

        try manifest.write(to: repository.toolsManifest)
        try libraryLicenses.write(to: repository.libraryLicenses)
        try repository.thirdPartyNotices.writeText(notices)
        try repository.sourceOffer.writeText(offer)
        try repository.projectFile.writeText(projectText)

        try checkout.writeReleaseNotes(ReleaseNotes.toolsUpdate(appVersion: release.version, update))

        say("Validating SwiftRip update before committing...")
        try RepositoryValidation.run(repository)

        try checkout.release(
            files: [
                repository.toolsManifest, repository.libraryLicenses, repository.projectFile,
                repository.thirdPartyNotices, repository.sourceOffer
            ],
            message: "Update bundled tools to HandBrake \(update.handBrakeVersion) and libdvdcss \(update.libdvdcssVersion)",
            author: "SwiftRip release automation"
        )
    }

    private func packageVersion(in manifest: Data, name: String) throws -> String {
        guard let object = try? JSONSerialization.jsonObject(with: manifest) as? [String: Any],
              let version = object["version"] as? String else {
            throw ScriptFailure("ERROR: \(name) is not a valid SwiftRip-Tools manifest.")
        }
        return version
    }
}
