//
//  RipSession.swift
//  SwiftRip
//

import Foundation

struct RipSession: Sendable {
    let input: DVDVolume
    /// The name asked for. Another app's file can be there by the time the rip ends.
    let outputURL: URL
    /// The rip's own file: where HandBrake writes it, then where it ended up. Nil
    /// before HandBrake launches, and if the rip left no file. HandBrake doesn't
    /// create it until it has scanned the disc.
    var movieURL: URL?
    let arguments: [String]
    var log: RipLog

    init(
        input: DVDVolume,
        outputURL: URL,
        arguments: [String],
        logDirectoryURL: URL,
        executablePath: String,
        libdvdcssPath: String,
        presetURL: URL
    ) {
        self.input = input
        self.outputURL = outputURL
        self.arguments = arguments

        let logURL = RipLog.makeFileURL(for: input, in: logDirectoryURL)
        self.log = RipLog(
            input: input,
            outputURL: outputURL,
            arguments: arguments,
            executablePath: executablePath,
            libdvdcssPath: libdvdcssPath,
            presetURL: presetURL,
            url: logURL,
            directoryURL: logDirectoryURL
        )
    }
}
