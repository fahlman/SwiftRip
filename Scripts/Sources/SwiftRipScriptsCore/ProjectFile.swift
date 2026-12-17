import Foundation

/// Reads and edits build settings in `project.pbxproj` text.
public enum ProjectFile {
    /// The value of the last `NAME = value;` line for a setting, as Xcode's
    /// last configuration listed wins in the old `awk` reader.
    public static func setting(_ name: String, in text: String) -> String? {
        var value: String?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let equals = line.range(of: " = ") else { continue }
            let key = line[..<equals.lowerBound].trimmingCharacters(in: .whitespaces)
            guard key == name else { continue }
            value = line[equals.upperBound...].replacingOccurrences(of: ";", with: "")
        }
        return value
    }

    /// Sets every `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION`.
    public static func settingVersions(marketing: DottedVersion, project: Int, in text: String) throws -> String {
        let marketingPattern = /(\bMARKETING_VERSION = )[0-9.]+(;)/
        let projectPattern = /(\bCURRENT_PROJECT_VERSION = )[0-9]+(;)/
        let marketingCount = text.matches(of: marketingPattern).count
        let projectCount = text.matches(of: projectPattern).count
        if marketingCount == 0 || projectCount == 0 {
            throw ScriptFailure("ERROR: Could not update Xcode versions: marketing=\(marketingCount), project=\(projectCount)")
        }
        return text
            .replacing(marketingPattern) { "\($0.1)\(marketing)\($0.2)" }
            .replacing(projectPattern) { "\($0.1)\(project)\($0.2)" }
    }

    /// The Sparkle package requirement's `minimumVersion`.
    public static func sparkleMinimumVersion(in text: String) -> String? {
        setting("minimumVersion", in: text)
    }

    /// Raises the Sparkle package requirement, used when Sparkle's major
    /// version changes.
    public static func settingSparkleMinimumVersion(_ version: DottedVersion, in text: String) throws -> String {
        let pattern = /(XCRemoteSwiftPackageReference "Sparkle".*?minimumVersion = )[0-9.]+(;)/.dotMatchesNewlines()
        guard let match = text.firstMatch(of: pattern) else {
            throw ScriptFailure("ERROR: Could not update the Sparkle minimum version")
        }
        var updated = text
        updated.replaceSubrange(match.range, with: "\(match.1)\(version)\(match.2)")
        return updated
    }
}

/// Reads and edits the Sparkle pin in `Package.resolved`, keeping the rest of
/// the file byte for byte.
public enum PackageResolved {
    public struct Pin: Equatable, Sendable {
        public var revision: String
        public var version: String

        public init(revision: String, version: String) {
            self.revision = revision
            self.version = version
        }
    }

    public static func sparklePin(in text: String) throws -> Pin {
        struct File: Decodable {
            struct Pin: Decodable {
                struct State: Decodable { var revision: String?; var version: String? }
                var identity: String
                var state: State
            }
            var pins: [Pin]
        }
        let file: File
        do {
            file = try JSONDecoder().decode(File.self, from: Data(text.utf8))
        } catch {
            throw ScriptFailure("ERROR: Package.resolved is not valid: \(error.localizedDescription)")
        }
        guard let pin = file.pins.first(where: { $0.identity == "sparkle" }),
              let revision = pin.state.revision, let version = pin.state.version else {
            throw ScriptFailure("ERROR: Sparkle pin was not found in Package.resolved")
        }
        return Pin(revision: revision, version: version)
    }

    /// Replaces the Sparkle pin's revision and version inside its own block.
    public static func settingSparklePin(_ pin: Pin, in text: String) throws -> String {
        guard let identity = text.range(of: #""identity" : "sparkle""#),
              let blockStart = text.range(of: "    {", options: .backwards, range: text.startIndex..<identity.lowerBound),
              let blockEndMarker = text.range(of: "\n    }", range: identity.upperBound..<text.endIndex) else {
            throw ScriptFailure("ERROR: Could not isolate Sparkle pin in Package.resolved")
        }
        let blockRange = blockStart.lowerBound..<blockEndMarker.upperBound
        var block = String(text[blockRange])

        let revisionPattern = /("revision"\s*:\s*")[^"]+("\s*)/
        let versionPattern = /("version"\s*:\s*")[^"]+("\s*)/
        guard let revision = block.firstMatch(of: revisionPattern) else {
            throw ScriptFailure("ERROR: Could not update Sparkle pin: revision=0")
        }
        block.replaceSubrange(revision.range, with: "\(revision.1)\(pin.revision)\(revision.2)")
        guard let version = block.firstMatch(of: versionPattern) else {
            throw ScriptFailure("ERROR: Could not update Sparkle pin: version=0")
        }
        block.replaceSubrange(version.range, with: "\(version.1)\(pin.version)\(version.2)")

        var updated = text
        updated.replaceSubrange(blockRange, with: block)
        return updated
    }
}
