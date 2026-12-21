//
//  OutputDirectoryTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct OutputDirectoryTests {
    private let suiteName = "OutputDirectoryTests-\(UUID().uuidString)"
    private let accessProvider = RipTestSupport.RecordingOutputDirectoryAccessProvider()

    private func makeSettings() throws -> AppSettings {
        AppSettings(
            userDefaults: try #require(UserDefaults(suiteName: suiteName)),
            fileManager: .default,
            bookmarks: RipTestSupport.PathBookmarks(),
            accessProvider: accessProvider
        )
    }

    private func removeDefaults() {
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
    }

    /// The Settings window changes the settings directly, without telling the
    /// main window's selected disc.
    @Test func ripUsesTheSettingsInForceWhenItStarts() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer {
            testEnvironment.cleanup()
            removeDefaults()
        }
        let oldDirectory = try RipTestSupport.makeOutputDirectory(named: "Old", in: testEnvironment.rootURL)
        let newDirectory = try RipTestSupport.makeOutputDirectory(named: "New", in: testEnvironment.rootURL)
        let settings = try makeSettings()
        try settings.setOutputDirectory(oldDirectory)

        let runner = RipTestSupport.ArgumentOutputCreatingHandBrakeRunner()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            handBrakeRunner: runner,
            appSettings: settings,
            logDirectoryOverride: testEnvironment.logDirectory
        )
        viewModel.selectDVD(DVDVolume(name: "MY_MOVIE", url: testEnvironment.dvd.url))
        #expect(viewModel.outputURL?.path == oldDirectory.appendingPathComponent("My Movie.m4v").path)

        try settings.setOutputDirectory(newDirectory)
        settings.outputFilenameFormat = .originalName
        await viewModel.startRip { _ in }

        let expectedPath = newDirectory.appendingPathComponent("MY_MOVIE.m4v").path
        #expect(runner.outputURLs.map(\.path) == [expectedPath])
        #expect(viewModel.outputURL?.path == expectedPath)
        #expect(accessProvider.accesses.map(\.url.path) == [newDirectory.path])
        #expect(accessProvider.accesses.first?.stopCount == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: oldDirectory.path).isEmpty)
    }

    @Test func missingFolderIsKeptAndUsedAgainOnceItReturns() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: rootURL)
            removeDefaults()
        }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        try makeSettings().setOutputDirectory(drive)

        // Opened with the drive disconnected.
        try FileManager.default.removeItem(at: drive)
        let settings = try makeSettings()
        #expect(settings.needsOutputDirectoryPermission)
        #expect(settings.isUsingDefaultOutputDirectory)
        #expect(settings.outputDirectoryURL == AppSettings.defaultMoviesDirectory(using: .default))
        #expect(settings.startAccessingOutputDirectory() == nil)

        // Connected again while SwiftRip is open.
        _ = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        #expect(!settings.needsOutputDirectoryPermission)
        #expect(settings.startAccessingOutputDirectory()?.url.path == drive.path)
        #expect(settings.outputDirectoryURL.path == drive.path)
        #expect(!settings.isUsingDefaultOutputDirectory)

        // And at the next launch.
        #expect(try makeSettings().outputDirectoryURL.path == drive.path)
    }

    @Test func resettingForgetsTheChosenFolder() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: rootURL)
            removeDefaults()
        }
        let settings = try makeSettings()
        try settings.setOutputDirectory(RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL))
        #expect(!settings.isUsingDefaultOutputDirectory)

        settings.resetOutputDirectoryToMovies()

        #expect(settings.isUsingDefaultOutputDirectory)
        #expect(try makeSettings().needsOutputDirectoryPermission)
    }
}
