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
