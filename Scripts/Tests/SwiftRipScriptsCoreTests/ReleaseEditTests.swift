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

    @Test func manifestTimestampsAreUTC() {
        #expect(utcTimestamp(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00Z")
    }

    @Test func refusesUnsafeWorkDirectories() {
        let root = URL(fileURLWithPath: "/tmp/swiftrip-checkout")
        #expect(throws: ScriptFailure.self) { try refuseUnsafePath(URL(fileURLWithPath: "/"), label: "work") }
        #expect(throws: ScriptFailure.self) {
            try refuseUnsafePath(FileManager.default.homeDirectoryForCurrentUser, label: "work")
        }
        #expect(throws: ScriptFailure.self) {
            try refuseUnsafePath(root.appending(path: "dist"), label: "work", insideOf: root)
        }
        #expect((try? refuseUnsafePath(URL(fileURLWithPath: "/tmp/swiftrip-work"), label: "work", insideOf: root)) != nil)
    }
}
