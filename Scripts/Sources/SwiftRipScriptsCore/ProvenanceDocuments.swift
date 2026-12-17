import Foundation

/// Edits `THIRD_PARTY_NOTICES.md` and `SOURCE_OFFER.md` when SwiftRip consumes
/// a new SwiftRip-Tools package, so they name the exact sources shipped.
public enum ProvenanceDocuments {
    /// Replaces every SwiftRip-HandBrake and SwiftRip-libdvdcss source tag.
    public static func settingSourceTags(handBrake: String, libdvdcss: String, in text: String) -> String {
        text
            .replacing(/swiftrip-handbrake-[0-9.]+/) { _ in handBrake }
            .replacing(/swiftrip-libdvdcss-[0-9.]+/) { _ in libdvdcss }
    }

    /// Points every SwiftRip-Tools `tree` or `blob` link at `revision`.
    ///
    /// The source offer must name the exact SwiftRip-Tools commit that matches
    /// the consumed package, never the moving repository. Every link to the
    /// repository's tree or blob is checked before anything is written: each
    /// must already carry a full lowercase commit SHA, and there must be at
    /// least one, or the offer has lost its pin.
    public static func settingToolsRevision(_ revision: String, repository: String, in text: String) throws -> String {
        guard isFullCommitSHA(revision) else {
            throw ScriptFailure("ERROR: SwiftRip-Tools revision must be a full 40-character SHA: \(revision)")
        }
        let prefix = "https://github.com/\(repository)/"
        var malformed: [String] = []
        var pinnedRanges: [Range<String.Index>] = []

        var searchStart = text.startIndex
        while let linkStart = text.range(of: prefix, range: searchStart..<text.endIndex) {
            searchStart = linkStart.upperBound
            let rest = text[linkStart.upperBound...]
            guard rest.hasPrefix("tree/") || rest.hasPrefix("blob/") else { continue }
            let revisionStart = text.index(linkStart.upperBound, offsetBy: 5)
            let revisionEnd = text[revisionStart...].firstIndex { !$0.isHexDigit } ?? text.endIndex
            let candidate = text[revisionStart..<revisionEnd]
            let terminator = revisionEnd < text.endIndex ? text[revisionEnd] : " "
            let endsCleanly = terminator == "/" || terminator == ")" || terminator == ">" || terminator == "#" || terminator.isWhitespace
            if candidate.count == 40, candidate.allSatisfy(\.isLowercaseHexDigit), endsCleanly {
                pinnedRanges.append(revisionStart..<revisionEnd)
            } else {
                let lineEnd = text[linkStart.lowerBound...].firstIndex { $0.isWhitespace || $0 == ")" } ?? text.endIndex
                malformed.append(String(text[linkStart.lowerBound..<lineEnd]))
            }
        }

        if !malformed.isEmpty {
            throw ScriptFailure("ERROR: SOURCE_OFFER.md has SwiftRip-Tools links without a full commit SHA:\n" + malformed.joined(separator: "\n"))
        }
        if pinnedRanges.isEmpty {
            throw ScriptFailure("ERROR: Could not update the SwiftRip-Tools revision links in SOURCE_OFFER.md")
        }

        var updated = text
        for range in pinnedRanges.reversed() {
            updated.replaceSubrange(range, with: revision.lowercased())
        }
        return updated
    }

    /// Sets one component's "Current SwiftRip-Tools target version" line,
    /// looking only inside that component's `## ` section so one component's
    /// version can never land on another's line.
    public static func settingTargetVersion(_ version: String, heading: String, in text: String) throws -> String {
        let marker = "- Current SwiftRip-Tools target version: "
        var lines = text.components(separatedBy: "\n")
        guard let headingIndex = lines.firstIndex(of: "## \(heading)") else {
            throw ScriptFailure("ERROR: THIRD_PARTY_NOTICES.md has no \"## \(heading)\" section.")
        }
        var index = headingIndex + 1
        while index < lines.count, !lines[index].hasPrefix("## ") {
            let line = lines[index]
            if line.hasPrefix(marker) {
                let rest = line.dropFirst(marker.count)
                let oldVersion = rest.prefix { $0.isASCIIDigit || $0 == "." }
                if !oldVersion.isEmpty {
                    lines[index] = marker + version + rest.dropFirst(oldVersion.count)
                    return lines.joined(separator: "\n")
                }
            }
            index += 1
        }
        throw ScriptFailure("ERROR: The \"## \(heading)\" section has no SwiftRip-Tools target version line.")
    }
}
