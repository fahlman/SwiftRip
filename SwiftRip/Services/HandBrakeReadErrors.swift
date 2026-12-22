//
//  HandBrakeReadErrors.swift
//  SwiftRip
//

import Foundation

/// Notices when HandBrake leaves out part of the movie because it couldn't read the
/// disc. It skips that part and carries on, and exits as if nothing had happened.
nonisolated struct HandBrakeReadErrors {
    private(set) var haveCutTheMovie = false
    private var isEncoding = false

    /// HandBrake first looks through the disc's titles. Errors from then say nothing
    /// about the movie. It prints both of these texts to the same channel, so they
    /// come in order.
    mutating func read(_ text: String) {
        if text.contains("Starting work at:") {
            isEncoding = true
        } else if isEncoding, text.contains("ERROR: dvdnav: Read Error") {
            haveCutTheMovie = true
        }
    }
}
