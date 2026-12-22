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

    private func makeSettings(
        bookmarks: RipTestSupport.PathBookmarks = RipTestSupport.PathBookmarks()
    ) throws -> AppSettings {
        AppSettings(
            userDefaults: try #require(UserDefaults(suiteName: suiteName)),
            fileManager: .default,
            bookmarks: bookmarks,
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
        #expect(runner.outputURLs.map { $0.deletingLastPathComponent().deletingLastPathComponent().path } == [newDirectory.path])
        #expect(viewModel.movieURL?.path == expectedPath)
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
        #expect(settings.hasChosenOutputDirectory)
        #expect(settings.outputDirectoryURL == AppSettings.defaultMoviesDirectory(using: .default))
        #expect(settings.startAccessingOutputDirectory() == nil)

        // Connected again while SwiftRip is open.
        _ = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        #expect(!settings.needsOutputDirectoryPermission)
        #expect(settings.startAccessingOutputDirectory()?.url.path == drive.path)
        #expect(settings.outputDirectoryURL.path == drive.path)

        // And at the next launch.
        #expect(try makeSettings().outputDirectoryURL.path == drive.path)
    }

    enum FolderFailure: CaseIterable {
        case deniedAccess, disappeared
    }

    /// Finding the folder isn't enough: the rip must be able to open it, and must
    /// never save in Movies or a folder it only remembers instead.
    @Test(arguments: FolderFailure.allCases)
    func ripAsksForAFolderWhenTheChosenOneCannotBeOpened(_ failure: FolderFailure) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer {
            testEnvironment.cleanup()
            removeDefaults()
        }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: testEnvironment.rootURL)
        let settings = try makeSettings()
        try settings.setOutputDirectory(drive)
        let runner = RipTestSupport.ArgumentOutputCreatingHandBrakeRunner()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            handBrakeRunner: runner,
            appSettings: settings,
            logDirectoryOverride: testEnvironment.logDirectory
        )
        viewModel.selectDVD(DVDVolume(name: "MY_MOVIE", url: testEnvironment.dvd.url))
        #expect(!viewModel.needsOutputDirectoryPermission)

        switch failure {
        case .deniedAccess: accessProvider.deniesAccess = true
        case .disappeared: try FileManager.default.removeItem(at: drive)
        }
        #expect(await viewModel.startRip { _ in } == .needsOutputDirectory)

        #expect(runner.outputURLs.isEmpty)
        #expect(viewModel.logFileURL == nil)
        #expect(viewModel.commandAvailability.canRip)
        #expect(settings.hasChosenOutputDirectory)

        // The same folder works again once it's back.
        accessProvider.deniesAccess = false
        _ = try RipTestSupport.makeOutputDirectory(named: "Drive", in: testEnvironment.rootURL)
        #expect(await viewModel.startRip { _ in } == .ended)
        #expect(runner.outputURLs.map { $0.deletingLastPathComponent().deletingLastPathComponent().path } == [drive.path])
        #expect(viewModel.movieURL?.path == drive.appendingPathComponent("My Movie.m4v").path)
    }

    @Test func renewalFailureKeepsAStaleBookmarkThatStillOpens() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: rootURL)
            removeDefaults()
        }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        try makeSettings().setOutputDirectory(drive)

        let settings = try makeSettings(
            bookmarks: RipTestSupport.PathBookmarks(isStale: true, canMakeBookmarks: false)
        )
        #expect(settings.startAccessingOutputDirectory()?.url.path == drive.path)
        #expect(try makeSettings().outputDirectoryURL.path == drive.path)
    }

    /// A file asked for by name stays put when Settings changes the folder. The
    /// main window's folder prompt is a new choice of where to save, so it wins.
    @Test func fileAskedForByNameIsKeptUntilTheMainWindowPicksAFolder() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer {
            testEnvironment.cleanup()
            removeDefaults()
        }
        let folder = try RipTestSupport.makeOutputDirectory(named: "Folder", in: testEnvironment.rootURL)
        let settings = try makeSettings()
        let runner = RipTestSupport.ArgumentOutputCreatingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            appSettings: settings
        )
        try "existing output".write(to: testEnvironment.outputURL, atomically: true, encoding: .utf8)

        try settings.setOutputDirectory(folder)
        await viewModel.startRip { _ in }
        let numberedURL = testEnvironment.rootURL.appendingPathComponent("Movie 2.m4v")
        #expect(viewModel.movieURL?.path == numberedURL.path)

        try "existing output".write(to: folder.appendingPathComponent("Movie.m4v"), atomically: true, encoding: .utf8)
        try viewModel.setOutputDirectory(folder)
        await viewModel.startRip { _ in }
        #expect(viewModel.movieURL?.path == folder.appendingPathComponent("Movie 2.m4v").path)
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
        #expect(settings.hasChosenOutputDirectory)

        settings.resetOutputDirectoryToMovies()

        #expect(!settings.hasChosenOutputDirectory)
        #expect(try makeSettings().needsOutputDirectoryPermission)
    }

    /// Reset works while the chosen folder's drive is away, and the folder stays
    /// forgotten when the drive returns.
    @Test func resettingWhileTheFolderIsMissingForgetsIt() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: rootURL)
            removeDefaults()
        }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        try makeSettings().setOutputDirectory(drive)
        try FileManager.default.removeItem(at: drive)

        let settings = try makeSettings()
        #expect(settings.hasChosenOutputDirectory)
        settings.resetOutputDirectoryToMovies()
        _ = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)

        #expect(!settings.hasChosenOutputDirectory)
        #expect(settings.startAccessingOutputDirectory() == nil)
        let reloadedSettings = try makeSettings()
        #expect(!reloadedSettings.hasChosenOutputDirectory)
        #expect(reloadedSettings.outputDirectoryURL == AppSettings.defaultMoviesDirectory(using: .default))
    }
}
