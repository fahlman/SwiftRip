//
//  OutputDirectoryFakes.swift
//  SwiftRipTests
//

import Foundation
import Synchronization
import Testing
@testable import SwiftRip

extension RipTestSupport {
    /// Bookmarks that hold a plain path, and like real ones can't be resolved
    /// while the folder is missing.
    nonisolated struct PathBookmarks: DirectoryBookmarking {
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

    /// Bookmarks to a drive that takes a while to answer. The app has to stay usable
    /// meanwhile, so `whileLooking` runs on the main thread each time.
    @MainActor
    final class SlowBookmarks: DirectoryBookmarking {
        var whileLooking: () -> Void = {}
        private let isStale: Bool

        init(isStale: Bool = false) {
            self.isStale = isStale
        }

        nonisolated func bookmarkData(for url: URL) throws -> Data {
            try PathBookmarks().bookmarkData(for: url)
        }

        nonisolated func resolve(_ bookmarkData: Data) throws -> (url: URL, isStale: Bool) {
            if Thread.isMainThread {
                Issue.record("Looking for the folder holds up the main thread.")
            } else {
                DispatchQueue.main.sync {
                    MainActor.assumeIsolated { whileLooking() }
                }
            }
            return try PathBookmarks(isStale: isStale).resolve(bookmarkData)
        }
    }

    /// Bookmarks whose first look fails, as for a drive that's away, but only once
    /// `failFirstLook()` says so. Later looks find the folder at once.
    nonisolated final class LateFailureBookmarks: DirectoryBookmarking {
        let firstLook: AsyncStream<Void>
        private let firstLookStarted: AsyncStream<Void>.Continuation
        private let firstLookMayFail = DispatchSemaphore(value: 0)
        private let lookCount = Mutex(0)

        init() {
            (firstLook, firstLookStarted) = AsyncStream.makeStream()
        }

        func failFirstLook() {
            firstLookMayFail.signal()
        }

        func bookmarkData(for url: URL) throws -> Data {
            try PathBookmarks().bookmarkData(for: url)
        }

        func resolve(_ bookmarkData: Data) throws -> (url: URL, isStale: Bool) {
            let look = lookCount.withLock {
                $0 += 1
                return $0
            }
            guard look == 1 else { return try PathBookmarks().resolve(bookmarkData) }

            firstLookStarted.finish()
            if Thread.isMainThread {
                // Waiting here would keep the test from ever going on.
                Issue.record("Looking for the folder holds up the main thread.")
            } else {
                firstLookMayFail.wait()
            }
            throw CocoaError(.fileNoSuchFile)
        }
    }

    /// A folder that stands in for a drive, which tests can disconnect.
    static func makeOutputDirectory(named name: String, in parentURL: URL) throws -> URL {
        let url = parentURL.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
