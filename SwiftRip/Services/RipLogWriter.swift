//
//  RipLogWriter.swift
//  SwiftRip
//

import Foundation

protocol RipLogWriting: Sendable {
    func start(log: RipLog) async -> Error?
    func append(_ text: String) async -> Error?
}

/// Writes one rip's log. Its first failure is returned from then on, since from
/// there the file is missing or incomplete, even if later writes succeed.
actor FileRipLogWriter: RipLogWriting {
    /// Set once the file exists.
    private var url: URL?
    private var firstFailure: Error?

    func start(log: RipLog) async -> Error? {
        do {
            try FileManager.default.createDirectory(at: log.directoryURL, withIntermediateDirectories: true)
            try Data(log.text.utf8).write(to: log.url, options: .withoutOverwriting)
            url = log.url
        } catch {
            firstFailure = error
        }

        return firstFailure
    }

    func append(_ text: String) async -> Error? {
        guard let url, !text.isEmpty else { return firstFailure }

        do {
            let handle = try FileHandle(forWritingTo: url)
            defer {
                try? handle.close()
            }

            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
        } catch {
            firstFailure = firstFailure ?? error
        }

        return firstFailure
    }
}
