//
//  HandBrakeDiagnostics.swift
//  SwiftRip
//

import Foundation

/// What HandBrake's own messages say about a rip that its exit code doesn't. It skips
/// what it can't read on the disc, carries on, and exits as if nothing had happened.
///
/// Its messages name discs and files too, so a line counts only if it begins the way
/// HandBrake begins that message.
nonisolated struct HandBrakeDiagnostics {
    private(set) var hasMissingParts = false
    private var isEncoding = false

    /// Reads one line. HandBrake prints all of these to standard error, so they come in
    /// order.
    mutating func read(_ line: HandBrakeOutput) {
        guard line.channel == .standardError else { return }

        // HandBrake first looks through the disc's titles. Errors from then say nothing
        // about the movie.
        if line.text.prefixMatch(of: #/\[\d\d:\d\d:\d\d\] Starting work at: /#) != nil {
            isEncoding = true
        } else if isEncoding, line.text.hasPrefix("ERROR: dvdnav: Read Error") {
            hasMissingParts = true
        }
    }
}
