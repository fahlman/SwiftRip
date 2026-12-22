//
//  OutputDirectoryBookmarkStore.swift
//  SwiftRip
//

import Darwin
import Foundation

/// Makes and opens the saved reference to a folder the user chose.
@MainActor
protocol DirectoryBookmarking {
    func bookmarkData(for url: URL) throws -> Data
    func resolve(_ bookmarkData: Data) throws -> (url: URL, isStale: Bool)
}

struct SecurityScopedBookmarks: DirectoryBookmarking {
    func bookmarkData(for url: URL) throws -> Data {
        try url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    func resolve(_ bookmarkData: Data) throws -> (url: URL, isStale: Bool) {
        var isStale = false
        let url = try URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        )
        return (url, isStale)
    }
}

/// Remembers the output folder the user chose. Only choosing another folder or
/// resetting replaces the choice: a folder that can't be opened now, such as
/// one on a drive that isn't connected, works again once it's back.
@MainActor
final class OutputDirectoryBookmarkStore {
    private static let bookmarkKey = "outputDirectoryBookmark"

    private let userDefaults: UserDefaults
    private let bookmarks: any DirectoryBookmarking
    private let accessProvider: any SecurityScopedResourceAccessProviding

    init(
        userDefaults: UserDefaults,
        bookmarks: any DirectoryBookmarking = SecurityScopedBookmarks(),
        accessProvider: any SecurityScopedResourceAccessProviding = DefaultSecurityScopedResourceAccessProvider()
    ) {
        self.userDefaults = userDefaults
        self.bookmarks = bookmarks
        self.accessProvider = accessProvider
    }

    var hasDirectory: Bool {
        userDefaults.data(forKey: Self.bookmarkKey) != nil
    }

    /// The chosen folder, or nil if there's none or it can't be found now.
    /// Finding it doesn't mean it can be opened; only starting access shows that.
    var availableDirectoryURL: URL? {
        resolvedBookmark?.url
    }

    func setDirectory(_ url: URL) throws {
        userDefaults.set(try bookmarks.bookmarkData(for: url), forKey: Self.bookmarkKey)
    }

    func forgetDirectory() {
        userDefaults.removeObject(forKey: Self.bookmarkKey)
    }

    func startAccessingDirectory() -> (any SecurityScopedResourceAccess)? {
        guard let bookmark = resolvedBookmark else { return nil }

        let access = accessProvider.startAccessing(bookmark.url)
        guard access.isAccessing else { return nil }

        if bookmark.isStale {
            // Renewing needs the access just started. If it fails, the old
            // bookmark still opened the folder, so keep that one.
            try? setDirectory(bookmark.url)
        }

        return access
    }

    private var resolvedBookmark: (url: URL, isStale: Bool)? {
        guard let bookmarkData = userDefaults.data(forKey: Self.bookmarkKey) else { return nil }
        return try? bookmarks.resolve(bookmarkData)
    }

    static func defaultMoviesDirectory(using fileManager: FileManager) -> URL {
        accountHomeDirectory(using: fileManager).appendingPathComponent("Movies", isDirectory: true)
    }

    private static func accountHomeDirectory(using fileManager: FileManager) -> URL {
        guard
            let passwordEntry = getpwuid(getuid()),
            let homeDirectory = passwordEntry.pointee.pw_dir
        else {
            return fileManager.homeDirectoryForCurrentUser
        }

        return URL(fileURLWithPath: String(cString: homeDirectory), isDirectory: true)
    }
}
