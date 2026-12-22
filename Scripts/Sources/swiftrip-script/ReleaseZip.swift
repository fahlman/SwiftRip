import Foundation
import SwiftRipScriptsCore

/// Packages, notarizes, staples and verifies an Apple silicon SwiftRip.app ZIP.
struct ReleaseZip {
    static let usage = """
    Usage: Scripts/swiftrip-script release-zip [options]

    Package, notarize, staple, and verify an Apple silicon SwiftRip.app ZIP.

    By default, this uses SWIFTRIP_RELEASE_APP_PATH. If it is not set, it builds a
    local Apple silicon Release app and signs it with Developer ID.

    Options:
      --app-path PATH           Signed app, exported app directory, or ZIP to package.
      --skip-notarization       Build/sign/package without submitting to Apple.
      --notary-profile NAME     notarytool keychain profile name.
      --team-id TEAMID          Apple Developer Team ID.
      --signing-identity NAME   Code signing identity for local fallback builds.
      --output-dir PATH         Directory for the final ZIP. Defaults to ./dist.
      -h, --help                Show this help.

    Environment variables:
      SWIFTRIP_RELEASE_APP_PATH
      SWIFTRIP_TEAM_ID
      SWIFTRIP_SIGNING_IDENTITY
      SWIFTRIP_NOTARY_PROFILE
      SWIFTRIP_NOTARY_APPLE_ID
      SWIFTRIP_NOTARY_PASSWORD
      SWIFTRIP_SPARKLE_FEED_URL

    Notarization requires a notarytool keychain profile or Apple notarization
    credentials provided through environment variables.
    """

    static let appName = "SwiftRip"
    static let architecture = "arm64"

    struct Options {
        var sourceAppPath = environmentValue("SWIFTRIP_RELEASE_APP_PATH")
        var skipNotarization = false
        var notaryProfile = environmentValue("SWIFTRIP_NOTARY_PROFILE")
        var teamID = environmentValue("SWIFTRIP_TEAM_ID") ?? "PUT2KYMV2W"
        var signingIdentity = environmentValue("SWIFTRIP_SIGNING_IDENTITY") ?? "Developer ID Application"
        var outputDirectory: URL?
        var sparkleFeedURL = environmentValue("SWIFTRIP_SPARKLE_FEED_URL") ?? "https://fahlman.github.io/SwiftRip/appcast.xml"

        /// Returns nil when help was printed.
        static func parse(_ arguments: inout Arguments) throws -> Options? {
            var options = Options()
            while let argument = arguments.next() {
                switch argument {
                case "--app-path": options.sourceAppPath = try arguments.value(for: argument)
                case "--skip-notarization": options.skipNotarization = true
                case "--notary-profile": options.notaryProfile = try arguments.value(for: argument)
                case "--team-id": options.teamID = try arguments.value(for: argument)
                case "--signing-identity": options.signingIdentity = try arguments.value(for: argument)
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
    let repository: Repository

    var outputDirectory: URL { options.outputDirectory ?? repository.path("dist") }

    /// Builds the ZIP and returns it, alone in a folder in `workDirectory`, which is an
    /// empty folder for everything the script makes. The output folder gets a copy:
    /// anyone can replace that one, so nothing that's published may come from it.
    /// With `expectedVersion`, stops before signing or notarizing an app of any other
    /// version.
    func run(in workDirectory: URL, expectedVersion: String? = nil) throws -> URL {
        let teamID = try require(options.teamID, named: "TEAM_ID")
        let notaryArguments = try notarizationArguments(teamID: teamID)
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        say("SwiftRip ZIP release")
        let source = options.sourceAppPath.map { URL(fileURLWithPath: $0) }
        let app: URL
        let builtLocally: Bool
        if let source {
            say("Source app:      \(source.path)")
            app = try copySourceApp(source, into: workDirectory)
            builtLocally = false
        } else {
            say("Source app:      local fallback build")
            app = try buildLocalApp(workDirectory: workDirectory)
            builtLocally = true
        }

        say("Root:            \(repository.root.path)")
        say("Team ID:         \(teamID)")
        say("Architecture:    \(Self.architecture)")
        say("Sparkle feed:    \(options.sparkleFeedURL)")
        say("Work dir:        \(workDirectory.path)")
        say("Output:          \(outputDirectory.path)")

        say()
        say("Removing extended attributes from app bundle...")
        try Tool.run("/usr/bin/xattr", ["-cr", app.path])

        let info = try appInfo(app)
        if let expectedVersion, info.version != expectedVersion {
            throw ScriptFailure("ERROR: The app is version \(info.version), not the \(expectedVersion) being released.")
        }
        let zipCopy = try OutputFile(outputDirectory.appending(path: "\(Self.appName)-\(info.version).zip"), madeFrom: source)
        let manifestCopy = try OutputFile(outputDirectory.appending(path: "\(Self.appName)-\(info.version)-manifest.json"), madeFrom: source)
        let finished = workDirectory.appending(path: "finished")
        try FileManager.default.createDirectory(at: finished, withIntermediateDirectories: false)
        let zip = finished.appending(path: zipCopy.url.lastPathComponent)

        if info.feedURL != options.sparkleFeedURL {
            throw ScriptFailure("ERROR: App has the wrong Sparkle feed URL.\nExpected: \(options.sparkleFeedURL)\nActual:   \(info.feedURL)")
        }

        if builtLocally {
            try sign(app, bundleIdentifier: info.bundleIdentifier, workDirectory: workDirectory)
        }
        try verify(app, bundleIdentifier: info.bundleIdentifier)

        if let notaryArguments {
            try notarize(app, version: info.version, notaryArguments: notaryArguments, workDirectory: workDirectory)
        } else {
            say("Skipped notarization.")
        }

        say()
        say("Creating release ZIP...")
        try Tool.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])
        let manifest = try makeManifest(
            info: info, zip: zip, copiedTo: zipCopy.url, notarized: notaryArguments != nil, in: workDirectory
        )
        try zipCopy.replace(with: zip)
        try manifestCopy.replace(with: manifest)

        say()
        say("Release ZIP is ready:")
        say(zipCopy.url.path)
        say("Release manifest:")
        say(manifestCopy.url.path)
        return zip
    }

    /// Has Apple notarize the app and attaches the ticket to it.
    private func notarize(_ app: URL, version: String, notaryArguments: [String], workDirectory: URL) throws {
        say()
        say("Creating notarization ZIP...")
        let zip = workDirectory.appending(path: "\(Self.appName)-\(version)-notary.zip")
        try Tool.run("/usr/bin/ditto", ["-c", "-k", "--keepParent", app.path, zip.path])

        say()
        say("Submitting ZIP for notarization...")
        try Tool.run("/usr/bin/xcrun", ["notarytool", "submit", zip.path, "--wait"] + notaryArguments)

        say()
        say("Stapling notarization ticket to app...")
        try Tool.run("/usr/bin/xcrun", ["stapler", "staple", app.path])
        try Tool.run("/usr/bin/xcrun", ["stapler", "validate", app.path])

        say()
        say("Assessing notarized app with Gatekeeper...")
        try Tool.run("/usr/sbin/spctl", ["--assess", "--type", "execute", "--verbose=4", app.path])
    }

    /// The notarytool credentials, or nil when notarization is skipped.
    private func notarizationArguments(teamID: String) throws -> [String]? {
        if options.skipNotarization {
            return nil
        }
        if let profile = options.notaryProfile {
            return ["--keychain-profile", profile]
        }
        if let appleID = environmentValue("SWIFTRIP_NOTARY_APPLE_ID"), let password = environmentValue("SWIFTRIP_NOTARY_PASSWORD") {
            return ["--apple-id", appleID, "--password", password, "--team-id", teamID]
        }
        throw ScriptFailure("""
        ERROR: Notarization needs --notary-profile.
        For GitHub Actions, set SWIFTRIP_NOTARY_APPLE_ID and SWIFTRIP_NOTARY_PASSWORD as secrets.
        Use --skip-notarization for a local packaging check without Apple notarization.
        """)
    }

    private struct AppInfo {
        var version: String
        var bundleIdentifier: String
        var feedURL: String
    }

    private func appInfo(_ app: URL) throws -> AppInfo {
        let plist = app.appending(path: "Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist),
              let version = info["CFBundleShortVersionString"] as? String,
              let bundleIdentifier = info["CFBundleIdentifier"] as? String,
              let feedURL = info["SUFeedURL"] as? String else {
            throw ScriptFailure("ERROR: Could not read the version, bundle identifier and feed URL from \(plist.path)")
        }
        return AppInfo(version: version, bundleIdentifier: bundleIdentifier, feedURL: feedURL)
    }

    /// Finds SwiftRip.app in an app, a folder, or a ZIP, and copies it into the work directory.
    private func copySourceApp(_ source: URL, into workDirectory: URL) throws -> URL {
        let destination = workDirectory.appending(path: "\(Self.appName).app")
        let extracted = workDirectory.appending(path: "extracted")
        try FileManager.default.createDirectory(at: extracted, withIntermediateDirectories: true)

        var searchRoot: URL?
        if source.isDirectory, source.pathExtension == "app" {
            try Tool.run("/usr/bin/ditto", [source.path, destination.path])
            return destination
        } else if source.isDirectory {
            searchRoot = source
        } else if source.exists, source.pathExtension == "zip" {
            try Tool.run("/usr/bin/ditto", ["-x", "-k", source.path, extracted.path])
            searchRoot = extracted
        }
        if let searchRoot, let found = findApp(in: searchRoot) {
            try Tool.run("/usr/bin/ditto", [found.path, destination.path])
            return destination
        }
        throw ScriptFailure("ERROR: Could not find \(Self.appName).app in:\n\(source.path)")
    }

    private func findApp(in root: URL, depth: Int = 5) -> URL? {
        guard depth >= 0, let children = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else {
            return nil
        }
        if let app = children.first(where: { $0.lastPathComponent == "\(Self.appName).app" && $0.isDirectory }) {
            return app
        }
        for child in children where child.isDirectory && child.pathExtension != "app" {
            if let app = findApp(in: child, depth: depth - 1) {
                return app
            }
        }
        return nil
    }

    private func buildLocalApp(workDirectory: URL) throws -> URL {
        let derivedData = workDirectory.appending(path: "DerivedData")
        let app = derivedData.appending(path: "Build/Products/Release/\(Self.appName).app")
        say()
        say("Building local Apple silicon release app...")
        try Tool.run("/usr/bin/xcodebuild", [
            "build", "-quiet",
            "-project", repository.project.path,
            "-scheme", "SwiftRip",
            "-configuration", "Release",
            "-destination", "generic/platform=macOS",
            "-derivedDataPath", derivedData.path,
            "ARCHS=arm64",
            "SWIFTRIP_TOOLS_ARCH=arm64",
            "SWIFTRIP_SPARKLE_FEED_URL=\(options.sparkleFeedURL)",
            "ENABLE_USER_SCRIPT_SANDBOXING=NO",
            "CODE_SIGNING_ALLOWED=NO",
            "CODE_SIGNING_REQUIRED=NO",
            "CODE_SIGN_IDENTITY=",
            "CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO"
        ])
        guard app.isDirectory else {
            throw ScriptFailure("ERROR: Built app was not found:\n\(app.path)")
        }
        return app
    }

    /// Signs a locally built app inside out: bundled tools, Sparkle, then the app.
    private func sign(_ app: URL, bundleIdentifier: String, workDirectory: URL) throws {
        let identity = try require(options.signingIdentity, named: "SIGNING_IDENTITY")
        let identities = try Tool.output("/usr/bin/security", ["find-identity", "-v", "-p", "codesigning"])
        if !identities.contains(identity) {
            throw ScriptFailure("ERROR: Code signing identity was not found in the keychain:\n\(identity)\n\nAvailable identities:\n\(identities)")
        }

        let entitlements = workDirectory.appending(path: "\(Self.appName)-signing.entitlements")
        try entitlements.writeText(
            try repository.appEntitlements.readText().replacingOccurrences(of: "$(PRODUCT_BUNDLE_IDENTIFIER)", with: bundleIdentifier)
        )

        func codesign(_ path: URL, entitlements: URL? = nil) throws {
            var arguments = ["--force", "--sign", identity, "--options", "runtime", "--timestamp"]
            if let entitlements {
                arguments += ["--entitlements", entitlements.path]
            }
            try Tool.run("/usr/bin/codesign", arguments + [path.path])
        }

        say()
        say("Signing bundled executable code...")
        try codesign(app.appending(path: "Contents/Frameworks/libdvdcss.2.dylib"))
        try codesign(app.appending(path: "Contents/MacOS/HandBrakeCLI"))

        let sparkle = app.appending(path: "Contents/Frameworks/Sparkle.framework")
        if sparkle.isDirectory {
            say()
            say("Signing Sparkle framework...")
            let current = sparkle.appending(path: "Versions/Current")
            // SwiftRip has the network client entitlement, so it doesn't ship
            // Sparkle's downloader service, which is for sandboxed apps without it.
            try removeTreeIfPresent(current.appending(path: "XPCServices/Downloader.xpc"))
            let installer = current.appending(path: "XPCServices/Installer.xpc")
            if installer.isDirectory { try codesign(installer) }
            let autoupdate = current.appending(path: "Autoupdate")
            if autoupdate.exists { try codesign(autoupdate) }
            let updater = current.appending(path: "Updater.app")
            if updater.isDirectory { try codesign(updater) }
            try codesign(sparkle)
        }

        say()
        say("Signing app bundle...")
        try codesign(app, entitlements: entitlements)
    }

    private func verify(_ app: URL, bundleIdentifier: String) throws {
        say()
        say("Verifying app signature and entitlements...")
        try BinaryChecks.verifySignature(app, deep: true)
        try Entitlements.of(app: app).requireReleasePolicy(bundleIdentifier: bundleIdentifier)

        say()
        say("Verifying Apple silicon app architecture...")
        try BinaryChecks.requireArm64Only(app.appending(path: "Contents/MacOS/\(Self.appName)"), label: "App executable")

        say()
        say("Verifying bundled executable code...")
        let handBrake = app.appending(path: "Contents/MacOS/HandBrakeCLI")
        let libdvdcss = app.appending(path: "Contents/Frameworks/libdvdcss.2.dylib")
        try BinaryChecks.verifySignature(handBrake)
        try BinaryChecks.verifySignature(libdvdcss)
        let sparkle = app.appending(path: "Contents/Frameworks/Sparkle.framework")
        if sparkle.isDirectory {
            try BinaryChecks.verifySignature(sparkle, deep: true)
        }
        try BinaryChecks.requireArm64Only(handBrake, label: "Bundled HandBrakeCLI")
        try BinaryChecks.requireArm64Only(libdvdcss, label: "Bundled libdvdcss.2.dylib")
        try BinaryChecks.requireNoPackageManagerLinks(handBrake, label: "Bundled HandBrakeCLI")
        try BinaryChecks.requireNoPackageManagerLinks(libdvdcss, label: "Frameworks libdvdcss.2.dylib")
    }

    private func makeManifest(info: AppInfo, zip: URL, copiedTo copy: URL, notarized: Bool, in workDirectory: URL) throws -> URL {
        let manifest = workDirectory.appending(path: "manifest.json")
        try ZipReleaseManifest(
            appName: Self.appName,
            version: info.version,
            bundleIdentifier: info.bundleIdentifier,
            architecture: Self.architecture,
            sparkleFeedURL: options.sparkleFeedURL,
            zipName: copy.lastPathComponent,
            zipPath: copy.path,
            zipSHA256: try sha256(of: zip),
            notarized: notarized,
            generatedAt: utcTimestamp()
        ).write(to: manifest)
        return manifest
    }
}
