//
//  OutputDirectoryFakes.swift
//  SwiftRipTests
//

import Foundation
@testable import SwiftRip

extension RipTestSupport {
    /// Bookmarks that hold a plain path, and like real ones can't be resolved
    /// while the folder is missing.
    struct PathBookmarks: DirectoryBookmarking {
        var isStale = false
        var canMakeBookmarks = true

        func bookmarkData(for url: URL) throws -> Data {
            guard canMakeBookmarks else { throw CocoaError(.fileReadNoPermission) }
            return Data(url.path.utf8)
        }

        func resolve(_ bookmarkData: Data) throws -> (url: URL, isStale: Bool) {
            let url = URL(fileURLWithPath: String(decoding: bookmarkData, as: UTF8.self), isDirectory: true)
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw CocoaError(.fileNoSuchFile)
            }
            return (url, isStale)
        }
    }

    /// A folder that stands in for a drive, which tests can disconnect.
    static func makeOutputDirectory(named name: String, in parentURL: URL) throws -> URL {
        let url = parentURL.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
