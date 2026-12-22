//
//  RipViewModelSelectionTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipViewModelSelectionTests {

    @Test(arguments: zip([OutputFilenameFormat.titleCase, .originalName], ["My Movie.m4v", "MY_MOVIE.m4v"]))
    func theFormatInSettingsNamesTheOutput(_ format: OutputFilenameFormat, _ expectedName: String) throws {
        let folderURL = try makeEmptyFolder()
        defer {
            try? FileManager.default.removeItem(at: folderURL)
        }

        let appSettings = try makeAppSettings(savingTo: folderURL)
        appSettings.outputFilenameFormat = format
        let viewModel = RipTestSupport.makeViewModel(appSettings: appSettings)
        viewModel.selectDVD(DVDVolume(id: "/Volumes/MY_MOVIE", name: "MY_MOVIE", path: "/Volumes/MY_MOVIE"))

        #expect(viewModel.outputURL?.path == folderURL.appendingPathComponent(expectedName).path)
    }

    @Test func theDateInTheOutputNameComesFromTheAppsClock() throws {
        let folderURL = try makeEmptyFolder()
        defer {
            try? FileManager.default.removeItem(at: folderURL)
        }

        let appSettings = try makeAppSettings(savingTo: folderURL)
        appSettings.outputFilenameFormat = .datedTitleCase
        let date = Date(timeIntervalSince1970: 1_767_323_045)
        let viewModel = RipTestSupport.makeViewModel(appSettings: appSettings, dateProvider: { date })
        viewModel.selectDVD(DVDVolume(id: "/Volumes/MY_MOVIE", name: "MY_MOVIE", path: "/Volumes/MY_MOVIE"))

        let expectedName = "My Movie - \(FileNameDate.day(date)).m4v"
        #expect(viewModel.outputURL?.path == folderURL.appendingPathComponent(expectedName).path)
    }

    @Test func setOutputURLNormalizesExtensionToM4V() {
        let viewModel = RipTestSupport.makeViewModel()
        viewModel.selectDVD(DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE"))
        viewModel.setOutputURL(URL(fileURLWithPath: "/tmp/Movie.mp4"))

        #expect(viewModel.outputURL?.path == "/tmp/Movie.m4v")
    }

    @Test func selectedOutputAvoidsExistingFiles() throws {
        let testDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: testDirectory)
        }
        try FileManager.default.createDirectory(at: testDirectory, withIntermediateDirectories: true)
        let existingOutputURL = testDirectory.appendingPathComponent("Movie.m4v")
        try "existing movie".write(to: existingOutputURL, atomically: true, encoding: .utf8)

        let viewModel = RipTestSupport.makeViewModel()
        viewModel.selectDVD(
            DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE"),
            outputURL: existingOutputURL
        )

        #expect(viewModel.outputURL == testDirectory.appendingPathComponent("Movie 2.m4v"))
    }

    @Test func chooseDVDSelectsValidDVDAndDefaultsOutputToMovies() throws {
        let dvdURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("MY_MOVIE", isDirectory: true)
        let videoTSURL = dvdURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: videoTSURL, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
        }

        let userDefaultsSuiteName = "RipViewModelSelectionTests-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: userDefaultsSuiteName))
        defer {
            userDefaults.removePersistentDomain(forName: userDefaultsSuiteName)
        }
        let appSettings = AppSettings(
            userDefaults: userDefaults,
            fileManager: .default
        )
        let viewModel = RipTestSupport.makeViewModel(
            dvdInputAccessProvider: RipTestSupport.RecordingDVDInputAccessProvider(),
            appSettings: appSettings
        )
        let didChooseDVD = viewModel.chooseDVD(at: dvdURL)

        #expect(didChooseDVD)
        let moviesURL = AppSettings.defaultMoviesDirectory(using: .default)

        #expect(viewModel.selectedDVD?.name == "MY_MOVIE")
        // Not the name: it depends on what the real Movies folder already has.
        #expect(viewModel.outputURL?.deletingLastPathComponent().path == moviesURL.path)
        #expect(viewModel.commandAvailability.canRip)
        #expect(viewModel.needsOutputDirectoryPermission)
    }

    @Test func chooseDVDRejectsFolderWithoutVideoTS() throws {
        let folderURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folderURL)
        }

        let inputAccessProvider = RipTestSupport.RecordingDVDInputAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            dvdInputAccessProvider: inputAccessProvider
        )
        let didChooseDVD = viewModel.chooseDVD(at: folderURL)

        #expect(!didChooseDVD)
        #expect(inputAccessProvider.startedURLs == [folderURL])
        #expect(inputAccessProvider.accesses.first?.stopCount == 1)
        #expect(viewModel.selectedDVD == nil)
        #expect(viewModel.outputURL == nil)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(viewModel.primaryAction == .chooseDVD)
        #expect(viewModel.statusMessage == AppStrings.chooseVideoTSFolder(directoryName: DVDVolume.videoTSDirectoryName))
    }

    @Test func chooseDVDRejectsVideoTSFolderSelection() throws {
        let dvdURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("MOVIE", isDirectory: true)
        let videoTSURL = dvdURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: videoTSURL, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
        }

        let viewModel = RipTestSupport.makeViewModel()
        let didChooseDVD = viewModel.chooseDVD(at: videoTSURL)

        #expect(!didChooseDVD)
        #expect(viewModel.selectedDVD == nil)
        #expect(viewModel.primaryAction == .chooseDVD)
        #expect(viewModel.statusMessage == AppStrings.chooseVideoTSFolder(directoryName: DVDVolume.videoTSDirectoryName))
    }

    @Test func chooseDVDReplacingSelectionStopsPreviousAccess() throws {
        let firstDVDURL = try makeDVDDirectory(named: "FIRST")
        let secondDVDURL = try makeDVDDirectory(named: "SECOND")
        defer {
            try? FileManager.default.removeItem(at: firstDVDURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: secondDVDURL.deletingLastPathComponent())
        }

        let inputAccessProvider = RipTestSupport.RecordingDVDInputAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            dvdInputAccessProvider: inputAccessProvider
        )

        #expect(viewModel.chooseDVD(at: firstDVDURL))
        #expect(viewModel.chooseDVD(at: secondDVDURL))

        #expect(inputAccessProvider.startedURLs == [firstDVDURL, secondDVDURL])
        #expect(inputAccessProvider.accesses[0].stopCount == 1)
        #expect(inputAccessProvider.accesses[1].stopCount == 0)
        #expect(viewModel.selectedDVD?.name == "SECOND")
    }

    @Test func defaultLogDirectoryUsesUserLibraryLogs() {
        let viewModel = RipTestSupport.makeViewModel()
        let expectedURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("SwiftRip", isDirectory: true)

        #expect(viewModel.defaultLogDirectory == expectedURL)
    }

    private func makeDVDDirectory(named name: String) throws -> URL {
        let dvdURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        let videoTSURL = dvdURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: videoTSURL, withIntermediateDirectories: true)
        return dvdURL
    }

    /// Empty, so no other movie has the expected name already.
    private func makeEmptyFolder() throws -> URL {
        let folderURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        return folderURL
    }

    private func makeAppSettings(savingTo folderURL: URL) throws -> AppSettings {
        let appSettings = RipTestSupport.makeTestAppSettings(bookmarks: RipTestSupport.PathBookmarks())
        try appSettings.setOutputDirectory(folderURL)
        return appSettings
    }
}
