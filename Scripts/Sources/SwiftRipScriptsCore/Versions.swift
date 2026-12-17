/// A dotted numeric version such as `2.11.0` or `1.8`.
public struct DottedVersion: Comparable, CustomStringConvertible, Sendable {
    public let components: [Int]

    /// Accepts only digits separated by single dots.
    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        var components: [Int] = []
        for part in parts {
            guard !part.isEmpty, part.allSatisfy(\.isASCIIDigit), let value = Int(part) else { return nil }
            components.append(value)
        }
        guard !components.isEmpty else { return nil }
        self.components = components
    }

    private init(components: [Int]) {
        self.components = components
    }

    public var description: String {
        components.map(String.init).joined(separator: ".")
    }

    /// Compares numerically, treating missing trailing parts as zero.
    public static func < (left: DottedVersion, right: DottedVersion) -> Bool {
        let width = max(left.components.count, right.components.count)
        let l = left.components + Array(repeating: 0, count: width - left.components.count)
        let r = right.components + Array(repeating: 0, count: width - right.components.count)
        return l.lexicographicallyPrecedes(r)
    }

    public static func == (left: DottedVersion, right: DottedVersion) -> Bool {
        !(left < right) && !(right < left)
    }

    /// Pads with zeros to at least `minimumComponents` parts, then adds one
    /// to the last part: `1.7` becomes `1.8` with 2, or `1.7.1` with 3.
    public func incrementingLast(minimumComponents: Int) -> DottedVersion {
        var parts = components
        while parts.count < minimumComponents {
            parts.append(0)
        }
        parts[parts.count - 1] += 1
        return DottedVersion(components: parts)
    }

    /// The next app version after an automatic Sparkle update: `1.7` → `1.8`.
    public var nextSparkleRelease: DottedVersion { incrementingLast(minimumComponents: 2) }

    /// The next app version after an automatic tools update: `1.7` → `1.7.1`.
    public var nextToolsRelease: DottedVersion { incrementingLast(minimumComponents: 3) }

    /// Whether this is a valid SwiftRip app version: two or three parts.
    public var isAppVersion: Bool { (2...3).contains(components.count) }
}

extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
    var isLowercaseHexDigit: Bool { isASCIIDigit || ("a"..."f").contains(self) }
    var isHexDigit: Bool { isLowercaseHexDigit || ("A"..."F").contains(self) }
}

/// Whether text is a full 40-character Git commit SHA (either case).
public func isFullCommitSHA(_ text: String) -> Bool {
    text.count == 40 && text.allSatisfy(\.isHexDigit)
}
