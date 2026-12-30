extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
    var isLowercaseHexDigit: Bool { isASCIIDigit || ("a"..."f").contains(self) }
    var isHexDigit: Bool { isLowercaseHexDigit || ("A"..."F").contains(self) }
}

/// Whether text is a full 40-character Git commit SHA (either case).
public func isFullCommitSHA(_ text: String) -> Bool {
    text.count == 40 && text.allSatisfy(\.isHexDigit)
}
