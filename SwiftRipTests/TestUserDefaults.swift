//
//  TestUserDefaults.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

/// Settings storage of a test's own. It's removed once nothing uses it.
/// `UserDefaults` is safe to use from any thread, but isn't marked `Sendable`. This adds
/// only a constant, so it's safe too.
nonisolated final class TestUserDefaults: UserDefaults, @unchecked Sendable {
    /// Where they're saved. An app with this bundle ID would find them there.
    let suiteName: String

    /// Without storage of its own the test fails, since anything else to use would be
    /// SwiftRip's real settings.
    static func make() throws -> TestUserDefaults {
        try #require(TestUserDefaults(named: "SwiftRipTests-\(UUID().uuidString)"))
    }

    private init?(named suiteName: String) {
        self.suiteName = suiteName
        super.init(suiteName: suiteName)
    }

    deinit {
        removePersistentDomain(forName: suiteName)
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
