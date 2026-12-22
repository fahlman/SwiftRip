import Foundation
import Testing
@testable import SwiftRipScriptsCore

struct VersionTests {
    @Test func comparesNumericallyWithMissingPartsAsZero() throws {
        let v = { (text: String) in try #require(DottedVersion(text)) }
        #expect(try v("2.11.0") > v("2.9.9"))
        #expect(try v("2.10") == v("2.10.0"))
        #expect(try !(v("2.11.0") > v("2.11.0")))
    }

    @Test func rejectsNonNumericVersions() {
        #expect(DottedVersion("v2.11.0") == nil)
        #expect(DottedVersion("2..1") == nil)
        #expect(DottedVersion("") == nil)
        #expect(DottedVersion("2.11.0-beta") == nil)
    }

    @Test func nextReleaseVersionsMatchEachUpdateKind() throws {
        #expect(try #require(DottedVersion("1.7")).nextSparkleRelease.description == "1.8")
        #expect(try #require(DottedVersion("2")).nextSparkleRelease.description == "2.1")
        #expect(try #require(DottedVersion("1.7.1")).nextSparkleRelease.description == "1.7.2")
        #expect(try #require(DottedVersion("1.7")).nextToolsRelease.description == "1.7.1")
        #expect(try #require(DottedVersion("1.7.1")).nextToolsRelease.description == "1.7.2")
    }

    @Test func recognizesFullCommitSHAs() {
        #expect(isFullCommitSHA("bef2743ccad93e1c04e70c44cd80252d90d2637f"))
        #expect(isFullCommitSHA("BEF2743CCAD93E1C04E70C44CD80252D90D2637F"))
        #expect(!isFullCommitSHA("bef2743"))
        #expect(!isFullCommitSHA("zef2743ccad93e1c04e70c44cd80252d90d2637f"))
    }
}

struct ProjectFileTests {
    let project = """
    \t\t\t\tCURRENT_PROJECT_VERSION = 14;
    \t\t\t\tMARKETING_VERSION = 1.7;
    \t\t\t\tCURRENT_PROJECT_VERSION = 14;
    \t\t\t\tMARKETING_VERSION = 1.7;
    \t\t94176DDA2FC66D2800F570D2 /* XCRemoteSwiftPackageReference "Sparkle" */ = {
    \t\t\trequirement = {
    \t\t\t\tkind = upToNextMajorVersion;
    \t\t\t\tminimumVersion = 2.6.4;
    \t\t\t};

    """

    @Test func readsSettings() {
        #expect(ProjectFile.setting("MARKETING_VERSION", in: project) == "1.7")
        #expect(ProjectFile.setting("CURRENT_PROJECT_VERSION", in: project) == "14")
        #expect(ProjectFile.sparkleMinimumVersion(in: project) == "2.6.4")
        #expect(ProjectFile.setting("SWIFT_VERSION", in: project) == nil)
    }

    @Test func setsEveryVersionSetting() throws {
        let updated = try ProjectFile.settingVersions(marketing: try #require(DottedVersion("1.8")), project: 15, in: project)
        #expect(updated.components(separatedBy: "MARKETING_VERSION = 1.8;").count == 3)
        #expect(updated.components(separatedBy: "CURRENT_PROJECT_VERSION = 15;").count == 3)
        #expect(!updated.contains("1.7;"))
    }

    @Test func failsWhenVersionSettingsAreMissing() {
        #expect(throws: ScriptFailure.self) {
            try ProjectFile.settingVersions(marketing: DottedVersion("1.8")!, project: 15, in: "SWIFT_VERSION = 6.0;")
        }
    }

    @Test func raisesTheSparkleRequirementOnly() throws {
        let updated = try ProjectFile.settingSparkleMinimumVersion(try #require(DottedVersion("3.0.0")), in: project)
        #expect(updated.contains("minimumVersion = 3.0.0;"))
        #expect(updated.contains("MARKETING_VERSION = 1.7;"))
    }
}

struct PackageResolvedTests {
    let resolved = """
    {
      "originHash" : "abc",
      "pins" : [
        {
          "identity" : "other",
          "kind" : "remoteSourceControl",
          "location" : "https://example.com/other",
          "state" : {
            "revision" : "1111111111111111111111111111111111111111",
            "version" : "1.0.0"
          }
        },
        {
          "identity" : "sparkle",
          "kind" : "remoteSourceControl",
          "location" : "https://github.com/sparkle-project/Sparkle",
          "state" : {
            "revision" : "bef2743ccad93e1c04e70c44cd80252d90d2637f",
            "version" : "2.11.0"
          }
        }
      ],
      "version" : 3
    }

    """

    @Test func readsTheSparklePin() throws {
        let pin = try PackageResolved.sparklePin(in: resolved)
        #expect(pin == .init(revision: "bef2743ccad93e1c04e70c44cd80252d90d2637f", version: "2.11.0"))
    }

    @Test func changesOnlyTheSparklePin() throws {
        let newPin = PackageResolved.Pin(revision: "2222222222222222222222222222222222222222", version: "2.12.0")
        let updated = try PackageResolved.settingSparklePin(newPin, in: resolved)
        #expect(try PackageResolved.sparklePin(in: updated) == newPin)
        #expect(updated.contains(#""revision" : "1111111111111111111111111111111111111111""#))
        #expect(updated.contains(#""version" : "1.0.0""#))
        #expect(updated.contains(#""version" : 3"#))
        #expect(updated.replacingOccurrences(of: "2222222222222222222222222222222222222222", with: "bef2743ccad93e1c04e70c44cd80252d90d2637f")
            .replacingOccurrences(of: "2.12.0", with: "2.11.0") == resolved)
    }

    @Test func failsWithoutASparklePin() {
        let noSparkle = resolved.replacingOccurrences(of: #""identity" : "sparkle""#, with: #""identity" : "notsparkle""#)
        #expect(throws: ScriptFailure.self) { try PackageResolved.sparklePin(in: noSparkle) }
        #expect(throws: ScriptFailure.self) {
            try PackageResolved.settingSparklePin(.init(revision: "x", version: "y"), in: noSparkle)
        }
    }
}

struct ProvenanceDocumentTests {
    let oldRevision = "11a279262d223ac65476a1372116a45f5c343ff2"
    let newRevision = "ABCDEF0123456789ABCDEF0123456789ABCDEF01"

    func offer(_ links: [String]) -> String {
        links.map { "- See [this](\($0)) for sources." }.joined(separator: "\n") + "\n"
    }

    @Test func pointsEveryToolsLinkAtTheNewRevision() throws {
        let text = offer([
            "https://github.com/fahlman/SwiftRip-Tools/tree/\(oldRevision)",
            "https://github.com/fahlman/SwiftRip-Tools/blob/\(oldRevision)/Scripts/build-libdvdcss.zsh",
            "https://github.com/fahlman/SwiftRip-Tools/blob/\(oldRevision)/Scripts/build-swiftrip-tools.zsh"
        ]) + "Repository: https://github.com/fahlman/SwiftRip-Tools\n"
        let updated = try ProvenanceDocuments.settingToolsRevision(newRevision, repository: "fahlman/SwiftRip-Tools", in: text)
        #expect(!updated.contains(oldRevision))
        #expect(updated.components(separatedBy: newRevision.lowercased()).count == 4)
        #expect(updated.contains("Repository: https://github.com/fahlman/SwiftRip-Tools\n"))
    }

    /// Codex-O1 on #25: one malformed link beside two valid ones must fail
    /// before anything is written.
    @Test func refusesAnOfferWithOneMalformedLink() {
        let text = offer([
            "https://github.com/fahlman/SwiftRip-Tools/tree/\(oldRevision)",
            "https://github.com/fahlman/SwiftRip-Tools/blob/main/Scripts/build-libdvdcss.zsh",
            "https://github.com/fahlman/SwiftRip-Tools/blob/\(oldRevision)/Scripts/build-swiftrip-tools.zsh"
        ])
        #expect(throws: ScriptFailure.self) {
            try ProvenanceDocuments.settingToolsRevision(newRevision, repository: "fahlman/SwiftRip-Tools", in: text)
        }
        let truncated = offer([
            "https://github.com/fahlman/SwiftRip-Tools/tree/\(oldRevision)",
            "https://github.com/fahlman/SwiftRip-Tools/tree/\(oldRevision.dropLast())",
            "https://github.com/fahlman/SwiftRip-Tools/blob/\(oldRevision)/Scripts/build-swiftrip-tools.zsh"
        ])
        #expect(throws: ScriptFailure.self) {
            try ProvenanceDocuments.settingToolsRevision(newRevision, repository: "fahlman/SwiftRip-Tools", in: truncated)
        }
    }

    /// Every page the offer promises has to be there, once: here one is missing,
    /// replaced by a second copy of another, repeated, or at the wrong path.
    @Test(arguments: [
        ["tree/SHA", "blob/SHA/Scripts/build-swiftrip-tools.zsh"],
        ["blob/SHA/Scripts/build-libdvdcss.zsh", "blob/SHA/Scripts/build-swiftrip-tools.zsh"],
        ["tree/SHA", "blob/SHA/Scripts/build-swiftrip-tools.zsh", "blob/SHA/Scripts/build-swiftrip-tools.zsh"],
        ["tree/SHA", "tree/SHA", "blob/SHA/Scripts/build-libdvdcss.zsh", "blob/SHA/Scripts/build-swiftrip-tools.zsh"],
        ["tree/SHA", "blob/SHA/build-libdvdcss.zsh", "blob/SHA/Scripts/build-swiftrip-tools.zsh"]
    ])
    func refusesAnOfferWithoutExactlyTheExpectedPages(_ pages: [String]) {
        let text = offer(pages.map {
            "https://github.com/fahlman/SwiftRip-Tools/" + $0.replacingOccurrences(of: "SHA", with: oldRevision)
        })
        #expect(throws: ScriptFailure.self) {
            try ProvenanceDocuments.settingToolsRevision(newRevision, repository: "fahlman/SwiftRip-Tools", in: text)
        }
    }

    @Test func thisRepositorysOfferCanBeUpdated() throws {
        let text = try Repository.current().sourceOffer.readText()
        let updated = try ProvenanceDocuments.settingToolsRevision(newRevision, repository: "fahlman/SwiftRip-Tools", in: text)
        #expect(updated.components(separatedBy: newRevision.lowercased()).count == 4)
    }

    @Test func refusesAnOfferWithNoPinnedLinks() {
        #expect(throws: ScriptFailure.self) {
            try ProvenanceDocuments.settingToolsRevision(newRevision, repository: "fahlman/SwiftRip-Tools", in: "No links here.\n")
        }
        #expect(throws: ScriptFailure.self) {
            try ProvenanceDocuments.settingToolsRevision("main", repository: "fahlman/SwiftRip-Tools", in: offer([
                "https://github.com/fahlman/SwiftRip-Tools/tree/\(oldRevision)"
            ]))
        }
    }

    let notices = """
    # Notices

    ## HandBrake / HandBrakeCLI

    - Source: swiftrip-handbrake-1.11.2
    - Current SwiftRip-Tools target version: 1.11.2

    ### Notes

    ## libdvdcss

    - Source: swiftrip-libdvdcss-1.6.0
    - Current SwiftRip-Tools target version: 1.6.0

    """

    /// The #22 regression: each version must land in its own section.
    @Test func setsEachComponentsTargetVersionInItsOwnSection() throws {
        var updated = try ProvenanceDocuments.settingTargetVersion("1.12.0", heading: "HandBrake / HandBrakeCLI", in: notices)
        updated = try ProvenanceDocuments.settingTargetVersion("1.7.0", heading: "libdvdcss", in: updated)
        let sections = updated.components(separatedBy: "## libdvdcss")
        #expect(sections[0].contains("target version: 1.12.0"))
        #expect(!sections[0].contains("1.7.0"))
        #expect(sections[1].contains("target version: 1.7.0"))
        #expect(!sections[1].contains("1.12.0"))
    }

    @Test func failsWhenASectionOrItsVersionLineIsMissing() {
        #expect(throws: ScriptFailure.self) {
            try ProvenanceDocuments.settingTargetVersion("1.0", heading: "Sparkle", in: notices)
        }
        let withoutLine = notices.replacingOccurrences(of: "- Current SwiftRip-Tools target version: 1.6.0\n", with: "")
        #expect(throws: ScriptFailure.self) {
            try ProvenanceDocuments.settingTargetVersion("1.7.0", heading: "libdvdcss", in: withoutLine)
        }
    }

    @Test func replacesSourceTags() {
        let updated = ProvenanceDocuments.settingSourceTags(
            handBrake: "swiftrip-handbrake-1.12.0", libdvdcss: "swiftrip-libdvdcss-1.7.0", in: notices
        )
        #expect(updated.contains("swiftrip-handbrake-1.12.0"))
        #expect(updated.contains("swiftrip-libdvdcss-1.7.0"))
        #expect(!updated.contains("swiftrip-handbrake-1.11.2"))
        #expect(!updated.contains("swiftrip-libdvdcss-1.6.0"))
    }
}

struct ReleaseCheckTests {
    @Test func releaseEntitlementPolicy() throws {
        let good = """
        com.apple.security.app-sandbox com.apple.security.files.user-selected.read-write
        com.apple.security.files.bookmarks.app-scope com.apple.security.network.client
        com.apple.security.temporary-exception.mach-lookup.global-name
        com.example.SwiftRip-spks com.example.SwiftRip-spki
        """
        try Entitlements(text: good).requireReleasePolicy(bundleIdentifier: "com.example.SwiftRip")
        #expect(throws: ScriptFailure.self) {
            try Entitlements(text: good + " com.apple.security.get-task-allow").requireReleasePolicy(bundleIdentifier: "com.example.SwiftRip")
        }
        #expect(throws: ScriptFailure.self) {
            try Entitlements(text: good + " com.apple.security.files.movies.read-write").requireReleasePolicy(bundleIdentifier: "com.example.SwiftRip")
        }
        #expect(throws: ScriptFailure.self) {
            try Entitlements(text: good.replacingOccurrences(of: "com.example.SwiftRip-spki", with: "")).requireReleasePolicy(bundleIdentifier: "com.example.SwiftRip")
        }
    }

    @Test func licenseNoticesMustMatchByteForByte() throws {
        let root = try TemporaryDirectory(prefix: "notices-repo")
        let repository = Repository(root: root.url)
        let app = try TemporaryDirectory(prefix: "notices-app")
        for notice in LicenseNotices.sources(in: repository) {
            try FileManager.default.createDirectory(at: notice.source.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("\(notice.name) text \n".utf8).write(to: notice.source)
            try Data("\(notice.name) text \n".utf8).write(to: app.url.appending(path: notice.name))
        }
        #expect(LicenseNotices.mismatches(appResources: app.url, repository: repository).isEmpty)

        try Data("Sparkle_LICENSE text\n".utf8).write(to: app.url.appending(path: "Sparkle_LICENSE"))
        try FileManager.default.removeItem(at: app.url.appending(path: "LICENSE"))
        let problems = LicenseNotices.mismatches(appResources: app.url, repository: repository)
        #expect(problems.count == 2)
        #expect(problems.contains { $0.hasPrefix("LICENSE ") })
        #expect(problems.contains { $0.hasPrefix("Sparkle_LICENSE ") })
    }

    /// macOS's own tools hold Intel code as well as Apple silicon code.
    @Test func refusesABinaryThatIsNotOnlyArm64() throws {
        #expect(throws: ScriptFailure.self) {
            try BinaryChecks.requireArm64Only(URL(filePath: "/bin/ls"), label: "ls")
        }
    }

    @Test(arguments: ["/opt/local/lib", "/opt/homebrew/opt/x264/lib", "/usr/local/lib"])
    func refusesLibrariesUsersDoNotHave(_ folder: String) throws {
        let system = "\t/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1356.0.0)"
        let binary = "/usr/local/build/HandBrakeCLI:"
        try BinaryChecks.requireNoPackageManagerLinks(inOtoolOutput: "\(binary)\n\(system)\n", label: "HandBrakeCLI")

        let library = "\t\(folder)/libx264.dylib (compatibility version 0.0.0, current version 0.0.0)"
        #expect(throws: ScriptFailure.self) {
            try BinaryChecks.requireNoPackageManagerLinks(
                inOtoolOutput: "\(binary)\n\(system)\n\(library)\n",
                label: "HandBrakeCLI"
            )
        }
    }

    @Test func manifestTimestampsAreUTC() {
        #expect(utcTimestamp(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00Z")
    }

    /// A finished run leaves nothing behind, and a failed one doesn't either.
    @Test(arguments: [true, false])
    func eachRunGetsItsOwnEmptyFolder(succeeds: Bool) throws {
        var folders: [URL] = []
        for _ in 1...2 {
            try? withTemporaryDirectory(prefix: "work") { folder in
                folders.append(folder)
                #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
                try folder.appending(path: "leftover").writeText("old")
                if !succeeds { throw ScriptFailure("failed") }
            }
        }
        #expect(Set(folders).count == 2)
        #expect(folders.allSatisfy { !$0.exists })
    }

    @Test func removingAFileLeavesWhatItLinksTo() throws {
        let output = try TemporaryDirectory(prefix: "output")
        let zip = output.url.appending(path: "SwiftRip-1.8.zip")
        try removeFileIfPresent(zip)

        let linked = output.url.appending(path: "linked.zip")
        try linked.writeText("kept")
        try FileManager.default.createSymbolicLink(at: zip, withDestinationURL: linked)
        try removeFileIfPresent(zip)
        #expect(try FileManager.default.contentsOfDirectory(atPath: output.url.path) == ["linked.zip"])
    }

    @Test func aFolderInAFilesPlaceIsKept() throws {
        let output = try TemporaryDirectory(prefix: "output")
        let zip = output.url.appending(path: "SwiftRip-1.8.zip")
        let kept = zip.appending(path: "inside/kept.txt")
        try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        try kept.writeText("kept")

        #expect(throws: ScriptFailure.self) { try removeFileIfPresent(zip) }
        #expect(try kept.readText() == "kept")
    }

    /// A release can be made from an earlier ZIP, and the new one could get its name.
    @Test(arguments: ["SwiftRip-1.8.zip", "SWIFTRIP-1.8.ZIP", "symbolic.zip", "hard.zip", "folder/SwiftRip-1.8.zip"])
    func theZIPBeingPackagedIsKept(_ input: String) throws {
        let output = try TemporaryDirectory(prefix: "output")
        let path = { output.url.appending(path: $0) }
        let zip = path("SwiftRip-1.8.zip")
        try zip.writeText("kept")
        try FileManager.default.createSymbolicLink(at: path("symbolic.zip"), withDestinationURL: zip)
        try FileManager.default.linkItem(at: zip, to: path("hard.zip"))
        try FileManager.default.createSymbolicLink(at: path("folder"), withDestinationURL: output.url)

        #expect(throws: ScriptFailure.self) { try removeFileIfPresent(zip, madeFrom: path(input)) }
        #expect(try zip.readText() == "kept")

        let other = path("other.zip")
        try other.writeText("another file")
        try removeFileIfPresent(zip, madeFrom: other)
        #expect(!zip.exists)
    }

    /// Option values can be passwords or tokens, so a failure never shows them.
    @Test func failuresDoNotShowOptionValues() {
        #expect(throws: ScriptFailure("/usr/bin/false notarytool submit failed with exit status 1.")) {
            try Tool.run("/usr/bin/false", ["notarytool", "submit", "--password", "secret"])
        }
        #expect(throws: ScriptFailure("/usr/bin/false failed with exit status 1.")) {
            try Tool.run("/usr/bin/false", ["-c", "header=secret", "push"])
        }
    }

    @Test func gitReadsTheTokenHeaderFromTheEnvironment() throws {
        let header = try Tool.output(
            "git", ["config", "--get-urlmatch", "http.extraheader", "https://github.com/fahlman/SwiftRip.git"],
            environment: gitAuthorization(token: "example")
        )
        #expect(header == "AUTHORIZATION: basic eC1hY2Nlc3MtdG9rZW46ZXhhbXBsZQ==\n")
    }
}

/// Publishes appcasts with real git, to a throwaway local remote.
struct AppcastFeedTests {
    let remote: TemporaryDirectory
    let elsewhere: TemporaryDirectory
    let appcast: URL

    init() throws {
        remote = try TemporaryDirectory(prefix: "remote")
        elsewhere = try TemporaryDirectory(prefix: "appcast")
        appcast = elsewhere.url.appending(path: "appcast.xml")
        try appcast.writeText("new")
        try Tool.run("git", ["init", "--quiet", "--bare", "--initial-branch=main"], in: remote.url)
    }

    /// Puts files on the remote's `gh-pages`, from a checkout that's then gone.
    private func publishPages(_ files: [String: String]) throws {
        let checkout = try TemporaryDirectory(prefix: "checkout")
        let pages = Repository(root: checkout.url)
        try pages.git(["init", "--quiet", "--initial-branch=gh-pages"])
        for (name, text) in files {
            try FileManager.default.createDirectory(at: pages.path(name).deletingLastPathComponent(), withIntermediateDirectories: true)
            try pages.path(name).writeText(text)
        }
        try pages.git(["add", "."])
        try pages.git(["-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "--quiet", "-m", "Pages"])
        try pages.git(["push", "--quiet", remote.url.path, "gh-pages"])
    }

    private func published(_ name: String) throws -> String {
        try Tool.output("git", ["show", "gh-pages:\(name)"], in: remote.url)
    }

    private func publishedCommit() -> String? {
        Tool.outputIfSuccessful("git", ["rev-parse", "--verify", "gh-pages"], in: remote.url)
    }

    @Test func everyFeedIsReplacedOnceTheReleaseIsOut() throws {
        try publishPages(["appcast.xml": "old", "index.html": "kept"])
        try AppcastFeeds.publish(appcast, message: "Publish", to: remote.url.path) {
            #expect(try published("appcast.xml") == "old")
        }
        for name in AppcastFeeds.fileNames {
            #expect(try published(name) == "new")
        }
        #expect(try published("index.html") == "kept")

        // The same appcast again, as when a release's ZIP is replaced.
        let commit = publishedCommit()
        var releases = 0
        try AppcastFeeds.publish(appcast, message: "Publish", to: remote.url.path) { releases += 1 }
        #expect(releases == 1)
        #expect(publishedCommit() == commit)
    }

    enum Obstacle: CaseIterable {
        case noPagesBranch, folderNamedLikeTheSecondFeed
    }

    @Test(arguments: Obstacle.allCases)
    func nothingIsReleasedIfItsFeedsCannotBeMade(_ obstacle: Obstacle) throws {
        if obstacle == .folderNamedLikeTheSecondFeed {
            try publishPages(["appcast.xml": "old", "appcast-arm64.xml/kept.txt": "kept"])
        }
        let commit = publishedCommit()

        var releases = 0
        #expect(throws: ScriptFailure.self) {
            try AppcastFeeds.publish(appcast, message: "Publish", to: remote.url.path) { releases += 1 }
        }
        #expect(releases == 0)
        #expect(publishedCommit() == commit)
    }

    /// Sparkle would offer users a download that isn't there.
    @Test func aFailedReleaseIsNotOffered() throws {
        try publishPages(["appcast.xml": "old"])
        #expect(throws: ScriptFailure("No release")) {
            try AppcastFeeds.publish(appcast, message: "Publish", to: remote.url.path) {
                throw ScriptFailure("No release")
            }
        }
        #expect(try published("appcast.xml") == "old")
    }

    @Test func aFeedThatCannotBePushedIsReported() throws {
        try publishPages(["appcast.xml": "old"])
        #expect {
            try AppcastFeeds.publish(appcast, message: "Publish", to: remote.url.path) {
                try publishPagesUpdate()
            }
        } throws: { ($0 as? ScriptFailure)?.message.contains("release is out") == true }
        #expect(try published("appcast.xml") == "someone else's")
    }

    /// Another publisher gets there first.
    private func publishPagesUpdate() throws {
        let checkout = try TemporaryDirectory(prefix: "checkout")
        let pages = Repository(root: checkout.url.appending(path: "pages"))
        try Tool.run("git", ["clone", "--quiet", "--branch", "gh-pages", remote.url.path, pages.root.path])
        try pages.path("appcast.xml").writeText("someone else's")
        try pages.git(["-c", "user.name=Test", "-c", "user.email=test@example.invalid", "commit", "--quiet", "-am", "Update"])
        try pages.git(["push", "--quiet", "origin", "gh-pages"])
    }
}

struct ReleaseVersionTests {
    let project = "\t\tCURRENT_PROJECT_VERSION = 15;\n\t\tMARKETING_VERSION = 1.8;\n"

    @Test func plansTheNextVersionBuildAndTag() throws {
        let sparkle = try ReleaseVersion(after: project, requested: nil, next: \.nextSparkleRelease)
        #expect(sparkle.tag == "v1.9")
        #expect(sparkle.build == 16)
        #expect(try ReleaseVersion(after: project, requested: nil, next: \.nextToolsRelease).tag == "v1.8.1")
        #expect(try ReleaseVersion(after: project, requested: "2.0", next: \.nextToolsRelease).tag == "v2.0")
    }

    @Test func refusesInvalidVersions() {
        for requested in ["2", "2.0.0.1", "v2.0", ""] {
            #expect(throws: ScriptFailure.self) {
                try ReleaseVersion(after: project, requested: requested, next: \.nextToolsRelease)
            }
        }
        #expect(throws: ScriptFailure.self) {
            try ReleaseVersion(after: "MARKETING_VERSION = 1.8;", requested: nil, next: \.nextToolsRelease)
        }
    }
}

/// Runs the update jobs' real git steps against a throwaway local remote.
struct ReleaseTaggingTests {
    let remote: TemporaryDirectory
    let checkout: TemporaryDirectory
    let repository: Repository
    let release: ReleaseVersion

    init() throws {
        remote = try TemporaryDirectory(prefix: "remote")
        checkout = try TemporaryDirectory(prefix: "checkout")
        repository = Repository(root: checkout.url)
        release = try ReleaseVersion(after: "MARKETING_VERSION = 1.8;\nCURRENT_PROJECT_VERSION = 15;", requested: nil, next: \.nextSparkleRelease)
        try Tool.run("git", ["init", "--quiet", "--bare", "--initial-branch=main"], in: remote.url)
        try repository.git(["init", "--quiet", "--initial-branch=main"])
        try repository.git(["remote", "add", "origin", remote.url.path])
    }

    @Test func pushesTheCommitAndItsTag() throws {
        try repository.requireUnusedTag(release)
        let file = repository.path("notes.md")
        try file.writeText("Notes\n")
        try repository.path("unrelated.md").writeText("Not part of the update\n")
        try repository.commitAndTag(release, files: [file], message: "Update", author: "Test", branch: "main")

        let commit = try repository.gitOutput(["rev-parse", "HEAD"])
        #expect(try Tool.output("git", ["rev-parse", "main"], in: remote.url) == commit)
        #expect(try Tool.output("git", ["rev-parse", "v1.9^{commit}"], in: remote.url) == commit)
        #expect(try Tool.output("git", ["ls-tree", "--name-only", "v1.9"], in: remote.url) == "notes.md\n")

        #expect(throws: ScriptFailure("ERROR: SwiftRip release tag already exists locally: v1.9")) {
            try repository.requireUnusedTag(release)
        }
        try repository.git(["tag", "-d", "v1.9"])
        #expect(throws: ScriptFailure("ERROR: SwiftRip release tag already exists remotely: v1.9")) {
            try repository.requireUnusedTag(release)
        }
    }

    /// An unreachable remote isn't proof that the tag is free.
    @Test func failsWhenTheRemoteCannotBeRead() throws {
        try repository.git(["remote", "set-url", "origin", remote.url.appending(path: "missing").path])
        #expect(throws: ScriptFailure.self) { try repository.requireUnusedTag(release) }
    }
}
