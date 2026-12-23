//
//  OutputDirectoryTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct OutputDirectoryTests {
    private let userDefaults: TestUserDefaults
    private let accessProvider = RipTestSupport.RecordingAccessProvider()

    init() throws {
        userDefaults = try TestUserDefaults.make()
    }

    private func makeSettings(
        bookmarks: RipTestSupport.PathBookmarks = RipTestSupport.PathBookmarks()
    ) -> AppSettings {
        AppSettings(
            userDefaults: userDefaults,
            fileManager: .default,
            bookmarks: bookmarks,
            accessProvider: accessProvider
        )
    }

    /// The Settings window changes the settings directly, without telling the
    /// main window's selected disc.
    @Test func ripUsesTheSettingsInForceWhenItStarts() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let oldDirectory = try RipTestSupport.makeOutputDirectory(named: "Old", in: testEnvironment.rootURL)
        let newDirectory = try RipTestSupport.makeOutputDirectory(named: "New", in: testEnvironment.rootURL)
        let settings = makeSettings()
        try settings.setOutputDirectory(oldDirectory)

        let runner = RipTestSupport.ArgumentOutputCreatingHandBrakeRunner()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            handBrakeRunner: runner,
            appSettings: settings,
            logDirectoryURL: testEnvironment.logDirectory
        )
        viewModel.selectDVD(DVDVolume(name: "MY_MOVIE", url: testEnvironment.dvd.url))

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
        }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        try makeSettings().setOutputDirectory(drive)

        // Opened with the drive disconnected.
        try FileManager.default.removeItem(at: drive)
        let settings = makeSettings()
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
        #expect(makeSettings().outputDirectoryURL.path == drive.path)
    }

    enum FolderFailure: CaseIterable {
        case deniedAccess, disappeared
    }

    /// Finding the folder isn't enough: the rip must be able to open it, and must
    /// never save in Movies or a folder it only remembers instead.
    @Test(arguments: FolderFailure.allCases)
    func ripAsksForAFolderWhenTheChosenOneCannotBeOpened(_ failure: FolderFailure) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: testEnvironment.rootURL)
        let settings = makeSettings()
        try settings.setOutputDirectory(drive)
        let runner = RipTestSupport.ArgumentOutputCreatingHandBrakeRunner()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            handBrakeRunner: runner,
            appSettings: settings,
            logDirectoryURL: testEnvironment.logDirectory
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
        }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        try makeSettings().setOutputDirectory(drive)

        let settings = makeSettings(
            bookmarks: RipTestSupport.PathBookmarks(isStale: true, canMakeBookmarks: false)
        )
        #expect(settings.startAccessingOutputDirectory()?.url.path == drive.path)
        #expect(makeSettings().outputDirectoryURL.path == drive.path)
    }

    /// The main window asks for a folder when a rip can't open one.
    @Test func aFolderPickedInTheMainWindowIsUsedForTheSelectedDisc() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let folder = try RipTestSupport.makeOutputDirectory(named: "Folder", in: testEnvironment.rootURL)
        try "existing output".write(to: folder.appendingPathComponent("Movie.m4v"), atomically: true, encoding: .utf8)
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.ArgumentOutputCreatingHandBrakeRunner()
        )

        try viewModel.setOutputDirectory(folder)
        await viewModel.startRip { _ in }
        #expect(viewModel.movieURL?.path == folder.appendingPathComponent("Movie 2.m4v").path)
    }

    @Test func resettingForgetsTheChosenFolder() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: rootURL)
        }
        let settings = makeSettings()
        try settings.setOutputDirectory(RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL))
        #expect(settings.hasChosenOutputDirectory)

        settings.resetOutputDirectoryToMovies()

        #expect(!settings.hasChosenOutputDirectory)
        #expect(makeSettings().needsOutputDirectoryPermission)
    }

    /// Reset works while the chosen folder's drive is away, and the folder stays
    /// forgotten when the drive returns.
    @Test func resettingWhileTheFolderIsMissingForgetsIt() throws {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: rootURL)
        }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)
        try makeSettings().setOutputDirectory(drive)
        try FileManager.default.removeItem(at: drive)

        let settings = makeSettings()
        #expect(settings.hasChosenOutputDirectory)
        settings.resetOutputDirectoryToMovies()
        _ = try RipTestSupport.makeOutputDirectory(named: "Drive", in: rootURL)

        #expect(!settings.hasChosenOutputDirectory)
        #expect(settings.startAccessingOutputDirectory() == nil)
        let reloadedSettings = makeSettings()
        #expect(!reloadedSettings.hasChosenOutputDirectory)
        #expect(reloadedSettings.outputDirectoryURL == AppSettings.defaultMoviesDirectory(using: .default))
    }
}
