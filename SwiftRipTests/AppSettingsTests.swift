//
//  AppSettingsTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct AppSettingsTests {

    @Test func defaultsUseCurrentAppBehavior() throws {
        let settings = try RipTestSupport.makeTestAppSettings()

        #expect(settings.completionSound == .glass)
        #expect(settings.isCompletionNotificationEnabled)
        #expect(settings.shouldRevealCompletedFile)
        #expect(!settings.shouldAutoEjectAfterSuccessfulRip)
        #expect(settings.outputFilenameFormat == .titleCase)
        #expect(!settings.hasAcknowledgedCurrentUsageNotice)
        #expect(!settings.hasChosenOutputDirectory)
        #expect(settings.needsOutputDirectoryPermission)
    }

    @Test func persistsCompletionAndFilenamePreferences() throws {
        let userDefaults = try TestUserDefaults.make()
        let settings = AppSettings(
            userDefaults: userDefaults,
            fileManager: .default
        )
        settings.completionSound = .hero
        settings.isCompletionNotificationEnabled = false
        settings.shouldRevealCompletedFile = false
        settings.shouldAutoEjectAfterSuccessfulRip = true
        settings.outputFilenameFormat = .datedTitleCase

        let reloadedSettings = AppSettings(
            userDefaults: userDefaults,
            fileManager: .default
        )
        #expect(reloadedSettings.completionSound == .hero)
        #expect(!reloadedSettings.isCompletionNotificationEnabled)
        #expect(!reloadedSettings.shouldRevealCompletedFile)
        #expect(reloadedSettings.shouldAutoEjectAfterSuccessfulRip)
        #expect(reloadedSettings.outputFilenameFormat == .datedTitleCase)
    }

    @Test func persistsUsageNoticeAcknowledgement() throws {
        let userDefaults = try TestUserDefaults.make()
        let settings = AppSettings(
            userDefaults: userDefaults,
            fileManager: .default
        )

        #expect(!settings.hasAcknowledgedCurrentUsageNotice)
        settings.acknowledgeCurrentUsageNotice()
        #expect(settings.hasAcknowledgedCurrentUsageNotice)

        let reloadedSettings = AppSettings(
            userDefaults: userDefaults,
            fileManager: .default
        )
        #expect(reloadedSettings.hasAcknowledgedCurrentUsageNotice)
    }

    @Test func invalidPersistedEnumValuesFallBackToDefaults() throws {
        let userDefaults = try TestUserDefaults.make()
        userDefaults.set("invalid-sound", forKey: "completionSound")
        userDefaults.set("invalid-format", forKey: "outputFilenameFormat")

        let settings = AppSettings(
            userDefaults: userDefaults,
            fileManager: .default
        )
        #expect(settings.completionSound == .glass)
        #expect(settings.outputFilenameFormat == .titleCase)
    }

    @Test func invalidOutputDirectoryBookmarkFallsBackToMovies() async throws {
        let userDefaults = try TestUserDefaults.make()
        userDefaults.set(Data("invalid bookmark data".utf8), forKey: "outputDirectoryBookmark")

        let settings = AppSettings(
            userDefaults: userDefaults,
            fileManager: .default
        )
        let moviesURL = AppSettings.defaultMoviesDirectory(using: .default)
        await settings.findOutputDirectory()

        #expect(settings.outputDirectoryURL == moviesURL)
        #expect(settings.hasChosenOutputDirectory)
        #expect(settings.needsOutputDirectoryPermission)
    }
}
