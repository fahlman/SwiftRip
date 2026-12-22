import Foundation

/// Reads build settings in `project.pbxproj` text.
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
}

/// Reads the Sparkle pin in `Package.resolved`.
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
}
