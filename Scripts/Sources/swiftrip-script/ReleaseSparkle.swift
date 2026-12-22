import Foundation
import SwiftRipScriptsCore

/// Packages the app ZIP, publishes the GitHub release, and publishes the
/// Sparkle appcast to GitHub Pages.
struct ReleaseSparkle {
    static let usage = """
    Usage: Scripts/swiftrip-script release-sparkle [options]

    Package an Apple silicon SwiftRip.app ZIP, upload it to a GitHub release,
    generate the Sparkle appcast, and publish the appcast to GitHub Pages.
    Publishing needs the GitHub CLI (gh).

    Options:
      --version VERSION         Release version. Defaults to MARKETING_VERSION.
      --release-tag TAG         GitHub release tag. Defaults to vVERSION.
      --title TITLE             GitHub release title. Defaults to SwiftRip VERSION.
      --notes-file PATH         Release notes file for the GitHub release.
      --notary-profile NAME     notarytool keychain profile name.
      --skip-notarization       Publish without notarizing. For a local check that
                                publishes nothing, use release-zip.
      --prerelease              Mark a newly created GitHub release as a prerelease.
      --output-dir PATH         Directory for built ZIPs. Defaults to ./dist/VERSION.
      --generate-appcast PATH   Sparkle generate_appcast executable.
      -h, --help                Show this help.

    Environment variables:
      SWIFTRIP_GITHUB_REPO
      SWIFTRIP_NOTARY_PROFILE
      SWIFTRIP_NOTARY_APPLE_ID
      SWIFTRIP_NOTARY_PASSWORD
      SWIFTRIP_GENERATE_APPCAST
      SWIFTRIP_GITHUB_TOKEN
      SWIFTRIP_SPARKLE_ED_KEY
      SWIFTRIP_RELEASE_ALLOW_CLOBBER
    """

    struct Options {
        var version: String?
        var releaseTag: String?
        var title: String?
        var notesFile: URL?
        var notaryProfile = environmentValue("SWIFTRIP_NOTARY_PROFILE")
        var skipNotarization = false
        var prerelease = false
        var outputDirectory: URL?
        var generateAppcast = environmentValue("SWIFTRIP_GENERATE_APPCAST").map { URL(fileURLWithPath: $0) }

        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--version": options.version = try arguments.value(for: argument)
                case "--release-tag": options.releaseTag = try arguments.value(for: argument)
                case "--title": options.title = try arguments.value(for: argument)
                case "--notes-file": options.notesFile = URL(fileURLWithPath: try arguments.value(for: argument))
                case "--notary-profile": options.notaryProfile = try arguments.value(for: argument)
                case "--skip-notarization": options.skipNotarization = true
                case "--prerelease": options.prerelease = true
                case "--output-dir": options.outputDirectory = URL(fileURLWithPath: try arguments.value(for: argument))
                case "--generate-appcast": options.generateAppcast = URL(fileURLWithPath: try arguments.value(for: argument))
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

    let ownerRepository = environmentValue("SWIFTRIP_GITHUB_REPO") ?? "fahlman/SwiftRip"
    let githubToken = environmentValue("SWIFTRIP_GITHUB_TOKEN") ?? environmentValue("GITHUB_TOKEN")
    let allowClobber = environmentValue("SWIFTRIP_RELEASE_ALLOW_CLOBBER") == "1"

    func run() throws {
        guard Tool.isAvailable("gh") else {
            throw ScriptFailure("ERROR: Publishing needs the GitHub CLI (gh).")
        }
        guard let version = options.version ?? marketingVersion() else {
            throw ScriptFailure("ERROR: Could not determine MARKETING_VERSION. Pass --version.")
        }
        let tag = options.releaseTag ?? "v\(version)"
        let title = options.title ?? "SwiftRip \(version)"
        let outputDirectory = options.outputDirectory ?? repository.path("dist/\(version)")

        say("SwiftRip Sparkle release")
        say("Version:        \(version)")
        say("Tag:            \(tag)")
        say("Repository:     \(ownerRepository)")
        say("Output:         \(outputDirectory.path)")

        var zipOptions = ReleaseZip.Options()
        zipOptions.outputDirectory = outputDirectory
        zipOptions.skipNotarization = options.skipNotarization
        zipOptions.notaryProfile = options.notaryProfile

        try withTemporaryDirectory(prefix: "swiftrip-release") { workDirectory in
            let zip = try ReleaseZip(options: zipOptions, repository: repository)
                .run(in: workDirectory, expectedVersion: version)

            // Publication is blocked unless the final ZIP carries the reviewed notices.
            try LicenseNotices.verify(zip: zip, appName: ReleaseZip.appName, repository: repository)

            try AppcastFeeds.publish(
                try makeAppcast(for: zip, tag: tag, workDirectory: workDirectory),
                message: "Publish Sparkle appcasts for \(version)",
                to: "https://github.com/\(ownerRepository).git",
                environment: githubToken.map(gitAuthorization) ?? [:]
            ) {
                try createOrUpdateRelease(tag: tag, title: title, version: version, assets: [zip])
            }
        }

        say()
        say("Sparkle release is published:")
        say("https://github.com/\(ownerRepository)/releases/tag/\(tag)")
        say("https://fahlman.github.io/SwiftRip/appcast.xml")
    }

    private func makeAppcast(for zip: URL, tag: String, workDirectory: URL) throws -> URL {
        let generateAppcast = options.generateAppcast ?? findGenerateAppcast(in: workDirectory)
        guard let generateAppcast, FileManager.default.isExecutableFile(atPath: generateAppcast.path) else {
            throw ScriptFailure("ERROR: Missing executable: \(generateAppcast?.path ?? "Sparkle generate_appcast")")
        }

        // It lists every ZIP in the folder, so this one gets a folder of its own.
        let releases = workDirectory.appending(path: "appcast-releases")
        try FileManager.default.createDirectory(at: releases, withIntermediateDirectories: false)
        try FileManager.default.copyItem(at: zip, to: releases.appending(path: zip.lastPathComponent))

        let appcast = workDirectory.appending(path: "appcast.xml")
        let arguments = [
            "--download-url-prefix", "https://github.com/\(ownerRepository)/releases/download/\(tag)/",
            "-o", appcast.path
        ]
        if let key = environmentValue("SWIFTRIP_SPARKLE_ED_KEY") {
            try Tool.run(generateAppcast.path, arguments + ["--ed-key-file", "-", releases.path], input: Data(key.utf8))
        } else {
            try Tool.run(generateAppcast.path, arguments + [releases.path])
        }
        return appcast
    }

    private func marketingVersion() -> String? {
        let settings = Tool.outputIfSuccessful("/usr/bin/xcodebuild", [
            "-project", repository.project.path, "-scheme", "SwiftRip", "-configuration", "Release", "-showBuildSettings"
        ])
        return settings.flatMap { ProjectFile.setting("MARKETING_VERSION", in: $0) }?.trimmingCharacters(in: .whitespaces)
    }

    /// Sparkle's `generate_appcast` from Xcode's resolved package artifacts.
    private func findGenerateAppcast(in workDirectory: URL) -> URL? {
        let suffix = "SourcePackages/artifacts/sparkle/Sparkle/bin/generate_appcast"
        let xcodeBuilds = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Developer/Xcode/DerivedData")
        for root in [workDirectory, xcodeBuilds] where root.isDirectory {
            let found = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }
                .filter { $0.path.hasSuffix(suffix) && !$0.isDirectory }
            if let last = found?.last {
                return last
            }
        }
        return nil
    }

    private func createOrUpdateRelease(tag: String, title: String, version: String, assets: [URL]) throws {
        let assetPaths = assets.map(\.path)
        if Tool.succeeds("gh", ["release", "view", tag, "--repo", ownerRepository]) {
            guard allowClobber else {
                throw ScriptFailure("ERROR: GitHub release already exists: \(tag)\nSet SWIFTRIP_RELEASE_ALLOW_CLOBBER=1 to replace existing release assets.")
            }
            try Tool.run("gh", ["release", "upload", tag] + assetPaths + ["--repo", ownerRepository, "--clobber"])
            return
        }

        var target = environmentValue("SWIFTRIP_RELEASE_TARGET")
            ?? (try? repository.gitOutput(["branch", "--show-current"]))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if target.isEmpty {
            target = try repository.gitOutput(["rev-parse", "HEAD"]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        var arguments = ["release", "create", tag] + assetPaths + ["--repo", ownerRepository, "--target", target, "--title", title]
        if let notes = options.notesFile {
            arguments += ["--notes-file", notes.path]
        } else {
            arguments += ["--notes", "SwiftRip \(version)"]
        }
        if options.prerelease {
            arguments.append("--prerelease")
        }
        try Tool.run("gh", arguments)
    }
}
