//
//  HandBrakeDiagnostics.swift
//  SwiftRip
//

import Foundation

/// What HandBrake's own messages say about a rip that its exit code doesn't. It skips
/// what it can't read on the disc, carries on, and exits as if nothing had happened. It
/// also uses one code for several problems.
///
/// Its messages name discs and files too, so a line counts only if it begins the way
/// HandBrake begins that message.
nonisolated struct HandBrakeDiagnostics {
    private(set) var hasMissingParts = false
    private var isEncoding = false
    private var lastErrorBeforeEncoding: String?
    private var foundNoTitle = false
    private var ranOutOfSpace = false

    /// Reads one line. HandBrake prints all of these to standard error, so they come in
    /// order.
    mutating func read(_ line: HandBrakeOutput) {
        guard line.channel == .standardError else { return }

        // HandBrake first looks through the disc's titles. Errors from then say nothing
        // about the movie.
        if line.text.prefixMatch(of: #/\[\d\d:\d\d:\d\d\] Starting work at: /#) != nil {
            isEncoding = true
        } else if line.text.hasPrefix("ERROR: ") {
            readError(line.text)
        } else if line.text.hasPrefix("No title found.") || line.text.hasPrefix("No main feature title found.") {
            foundNoTitle = true
        }
    }

    private mutating func readError(_ text: String) {
        if text.prefixMatch(of: Self.fullDriveMessage) != nil {
            ranOutOfSpace = true
        }
        guard isEncoding else {
            lastErrorBeforeEncoding = text
            return
        }

        // HandBrake holds back an error that repeats, and prints it once more right before
        // the next one, even if that comes while encoding. If the next one is the same
        // error again, it's printed too. So skipping one copy can only miss an error that
        // came again within a second.
        let wasHeldBack = text == lastErrorBeforeEncoding
        lastErrorBeforeEncoding = nil
        if !wasHeldBack, text.hasPrefix("ERROR: dvdnav: Read Error") {
            hasMissingParts = true
        }
    }

    private static var fullDriveMessage: Regex<Substring> {
        #/ERROR: avformatMux: track \d+, av_interleaved_write_frame failed with error 'No space left on device'/#
    }

    /// Why HandBrake exited with this code. 2 is `HB_ERROR_WRONG_INPUT`, which it also uses
    /// for a codec it doesn't know, and 5 is `HB_ERROR_READ`. It has no code for a full drive.
    func failureCause(exitCode: Int32) -> RipFailureCause {
        if ranOutOfSpace {
            return .fullOutputDrive
        }

        switch exitCode {
        case 2 where foundNoTitle:
            return .noMovieFound
        case 5:
            return .unreadableDisc
        default:
            return .unknown
        }
    }
}
