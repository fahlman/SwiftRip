//
//  TestUserDefaults.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

/// Settings storage of a test's own. It's removed once nothing uses it.
/// `@unchecked Sendable` only repeats what `UserDefaults` declares.
nonisolated final class TestUserDefaults: UserDefaults, @unchecked Sendable {
    private let ownSuiteName: String

    /// Without storage of its own the test fails, since anything else to use would be
    /// SwiftRip's real settings.
    static func make() throws -> TestUserDefaults {
        try #require(TestUserDefaults(named: "SwiftRipTests-\(UUID().uuidString)"))
    }

    private init?(named suiteName: String) {
        ownSuiteName = suiteName
        super.init(suiteName: suiteName)
    }

    deinit {
        removePersistentDomain(forName: ownSuiteName)
    }
}

extension RipTestSupport {
    @MainActor
    static func makeTestAppSettings() throws -> AppSettings {
        AppSettings(
            userDefaults: try TestUserDefaults.make(),
            fileManager: .default,
            bookmarks: PathBookmarks(),
            accessProvider: RecordingAccessProvider()
        )
    }
}
