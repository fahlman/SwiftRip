//
//  RipSession.swift
//  SwiftRip
//

import Foundation

struct RipSession: Sendable {
    let input: DVDVolume
    /// The name asked for. Another app's file can be there by the time the rip ends.
    let outputURL: URL
    let logFileURL: URL
    /// The rip's own file: where HandBrake is writing it, then where it ended up.
    /// Nil until HandBrake has scanned the disc, and if the rip left no file.
    var movieURL: URL?
}
