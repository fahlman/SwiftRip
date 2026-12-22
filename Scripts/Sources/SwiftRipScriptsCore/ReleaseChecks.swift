import Foundation

/// The license notices every SwiftRip app must carry in
/// `Contents/Resources`, each byte for byte identical to the reviewed copy at
/// the release commit.
public enum LicenseNotices {
    public static func sources(in repository: Repository) -> [(name: String, source: URL)] {
        [
            ("HandBrake_COPYING", repository.path("SwiftRip/Resources/Licenses/HandBrake_COPYING")),
            ("LICENSE", repository.path("LICENSE")),
            ("Sparkle_LICENSE", repository.sparkleLicense),
            ("libdvdcss_COPYING", repository.path("SwiftRip/Resources/Licenses/libdvdcss_COPYING"))
        ]
    }

    /// The notices missing from, or different in, an app's resources.
    public static func mismatches(appResources: URL, repository: Repository) -> [String] {
        sources(in: repository).compactMap { notice in
            let bundled = try? Data(contentsOf: appResources.appending(path: notice.name))
            let reviewed = try? Data(contentsOf: notice.source)
            if let bundled, let reviewed, bundled == reviewed {
                return nil
            }
            return "\(notice.name) is missing or differs from \(notice.source.path)."
        }
    }

    /// Blocks publication unless the final ZIP carries the reviewed notices.
    public static func verify(zip: URL, appName: String, repository: Repository) throws {
        let expanded = try TemporaryDirectory(prefix: "swiftrip-zip-notices")
        try Tool.run("/usr/bin/ditto", ["-x", "-k", zip.path, expanded.url.path])
        let resources = expanded.url.appending(path: "\(appName).app/Contents/Resources")
        let problems = mismatches(appResources: resources, repository: repository)
        if !problems.isEmpty {
            for problem in problems {
                say("ERROR: \(problem) (in \(zip.lastPathComponent))")
            }
            throw ScriptFailure("ERROR: Not publishing: the release ZIP lacks the reviewed license notices.")
        }
        say("License notices in the release ZIP match the reviewed sources.")
    }
}

/// Checks on a signed app's entitlements, read from `codesign -d`.
public struct Entitlements {
    public let text: String

    public init(text: String) {
        self.text = text
    }

    public static func of(app: URL) throws -> Entitlements {
        let output = Tool.outputIfSuccessful("/usr/bin/codesign", ["-d", "--entitlements", "-", app.path]) ?? ""
        return Entitlements(text: output)
    }

    public func contains(_ entitlement: String) -> Bool {
        text.contains(entitlement)
    }

    public func requirePresent(_ entitlements: [String]) throws {
        for entitlement in entitlements where !contains(entitlement) {
            throw ScriptFailure("ERROR: Missing expected entitlement: \(entitlement)")
        }
    }

    public func requireAbsent(_ entitlements: [String]) throws {
        for entitlement in entitlements where contains(entitlement) {
            throw ScriptFailure("ERROR: Found unwanted entitlement: \(entitlement)")
        }
    }

    /// The release app's full entitlement policy.
    public func requireReleasePolicy(bundleIdentifier: String) throws {
        if contains("com.apple.security.get-task-allow") {
            throw ScriptFailure("ERROR: Release app has the debug get-task-allow entitlement.")
        }
        try requirePresent([
            "com.apple.security.app-sandbox",
            "com.apple.security.files.user-selected.read-write",
            "com.apple.security.files.bookmarks.app-scope",
            "com.apple.security.network.client",
            "com.apple.security.temporary-exception.mach-lookup.global-name",
            "\(bundleIdentifier)-spks",
            "\(bundleIdentifier)-spki"
        ])
        try requireAbsent([
            "com.apple.security.files.movies.read-write",
            "com.apple.security.temporary-exception.shared-preference.read-write",
            "PRODUCT_BUNDLE_IDENTIFIER"
        ])
    }
}

/// Checks bundled executables are Apple silicon and self-contained.
public enum BinaryChecks {
    /// Where MacPorts and Homebrew put libraries, which users' Macs don't have.
    private static let packageManagerFolders = ["/opt/local/", "/opt/homebrew/", "/usr/local/"]

    public static func requireArm64Only(_ binary: URL, label: String) throws {
        // Not `file`, which also prints the path, where "arm64" can be a folder's name.
        let architectures = try Tool.output("/usr/bin/lipo", ["-archs", binary.path])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        print("\(label): \(architectures)")
        if architectures != "arm64" {
            throw ScriptFailure("ERROR: \(label) must be arm64 only, but contains: \(architectures)")
        }
    }

    public static func requireNoPackageManagerLinks(_ binary: URL, label: String) throws {
        try requireNoPackageManagerLinks(
            inOtoolOutput: Tool.output("/usr/bin/otool", ["-L", binary.path]),
            label: label
        )
    }

    static func requireNoPackageManagerLinks(inOtoolOutput output: String, label: String) throws {
        // The first line is the binary's own path.
        for line in output.split(separator: "\n").dropFirst() {
            if packageManagerFolders.contains(where: { line.contains($0) }) {
                throw ScriptFailure(
                    "ERROR: \(label) links against a library users' Macs don't have: "
                        + line.trimmingCharacters(in: .whitespaces)
                )
            }
        }
    }

    public static func verifySignature(_ path: URL, deep: Bool = false) throws {
        try Tool.run("/usr/bin/codesign", ["--verify"] + (deep ? ["--deep"] : []) + ["--strict", "--verbose=2", path.path])
    }
}

/// The JSON manifest written next to each release ZIP.
public struct ZipReleaseManifest: Codable, Equatable {
    public var appName: String
    public var version: String
    public var bundleIdentifier: String
    public var architecture: String
    public var sparkleFeedURL: String
    public var appPath: String
    public var zipName: String
    public var zipPath: String
    public var zipSHA256: String
    public var notarized: Bool
    public var generatedAt: String

    public init(
        appName: String, version: String, bundleIdentifier: String, architecture: String,
        sparkleFeedURL: String, appPath: String, zipName: String, zipPath: String,
        zipSHA256: String, notarized: Bool, generatedAt: String
    ) {
        self.appName = appName
        self.version = version
        self.bundleIdentifier = bundleIdentifier
        self.architecture = architecture
        self.sparkleFeedURL = sparkleFeedURL
        self.appPath = appPath
        self.zipName = zipName
        self.zipPath = zipPath
        self.zipSHA256 = zipSHA256
        self.notarized = notarized
        self.generatedAt = generatedAt
    }

    public func write(to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try (encoder.encode(self) + Data("\n".utf8)).write(to: url)
    }
}

/// A UTC time such as `2026-12-16T21:04:05Z`, as the manifests use.
public func utcTimestamp(_ date: Date = Date()) -> String {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime]
    formatter.timeZone = TimeZone(identifier: "UTC")
    return formatter.string(from: date)
}

/// SHA-256 of a file, as lowercase hex.
public func sha256(of file: URL) throws -> String {
    let output = try Tool.output("/usr/bin/shasum", ["-a", "256", file.path])
    guard let digest = output.split(separator: " ").first else {
        throw ScriptFailure("ERROR: Could not hash \(file.path)")
    }
    return String(digest)
}
