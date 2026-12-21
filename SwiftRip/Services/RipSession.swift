//
//  RipSession.swift
//  SwiftRip
//

import Foundation

struct RipSession: Sendable {
    let input: DVDVolume
    /// Where the movie goes. Another app can take the name during the rip, so this
    /// changes to where the movie ended up.
    var outputURL: URL
    let workingFile: RipWorkingFile
    let arguments: [String]
    var log: RipLog

    init(
        input: DVDVolume,
        outputURL: URL,
        workingFile: RipWorkingFile,
        arguments: [String],
        logDirectoryURL: URL,
        executablePath: String,
        libdvdcssPath: String,
        presetURL: URL
    ) {
        self.input = input
        self.outputURL = outputURL
        self.workingFile = workingFile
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
