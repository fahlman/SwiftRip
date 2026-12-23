//
//  RipViewModelSelectionTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipViewModelSelectionTests {

    @Test func theDateInTheOutputNameComesFromTheAppsClock() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        testEnvironment.appSettings.outputFilenameFormat = .datedTitleCase
        let date = Date(timeIntervalSince1970: 1_767_323_045)
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: true),
            dateProvider: { date }
        )

        await viewModel.startRip { _ in }

        #expect(viewModel.movieURL?.lastPathComponent == "Movie - \(FileNameDate.day(date)).m4v")
    }

    @Test func chooseDVDSelectsValidDVDAndDefaultsOutputToMovies() async throws {
        let dvdURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("MY_MOVIE", isDirectory: true)
        let videoTSURL = dvdURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: videoTSURL, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
        }

        let viewModel = RipTestSupport.makeViewModel(appSettings: try RipTestSupport.makeTestAppSettings())
        let selection = await viewModel.chooseDVD(at: dvdURL)

        #expect(selection == .selected)
        let moviesURL = AppSettings.defaultMoviesDirectory(using: .default)

        #expect(viewModel.selectedDVD?.name == "MY_MOVIE")
        #expect(viewModel.defaultOutputDirectory == moviesURL)
        #expect(viewModel.commandAvailability.canRip)
        #expect(viewModel.needsOutputDirectoryPermission)
    }

    @Test func chooseDVDRejectsFolderWithoutVideoTS() async throws {
        let folderURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folderURL)
        }

        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: try RipTestSupport.makeTestAppSettings()
        )
        let selection = await viewModel.chooseDVD(at: folderURL)

        #expect(selection == .notADVD)
        #expect(inputAccessProvider.accesses.map(\.url) == [folderURL])
        #expect(inputAccessProvider.accesses.first?.stopCount == 1)
        #expect(viewModel.selectedDVD == nil)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(!viewModel.hasSelectedDVD)
    }

    @Test func chooseDVDRejectsVideoTSFolderSelection() async throws {
        let dvdURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent("MOVIE", isDirectory: true)
        let videoTSURL = dvdURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: videoTSURL, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
        }

        let viewModel = RipTestSupport.makeViewModel(appSettings: try RipTestSupport.makeTestAppSettings())
        let selection = await viewModel.chooseDVD(at: videoTSURL)

        #expect(selection == .notADVD)
        #expect(viewModel.selectedDVD == nil)
        #expect(!viewModel.hasSelectedDVD)
    }

    @Test func chooseDVDReplacingSelectionStopsPreviousAccess() async throws {
        let firstDVDURL = try makeDVDDirectory(named: "FIRST")
        let secondDVDURL = try makeDVDDirectory(named: "SECOND")
        defer {
            try? FileManager.default.removeItem(at: firstDVDURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: secondDVDURL.deletingLastPathComponent())
        }

        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: try RipTestSupport.makeTestAppSettings()
        )

        #expect(await viewModel.chooseDVD(at: firstDVDURL) == .selected)
        #expect(await viewModel.chooseDVD(at: secondDVDURL) == .selected)

        #expect(inputAccessProvider.accesses.map(\.url) == [firstDVDURL, secondDVDURL])
        #expect(inputAccessProvider.accesses[0].stopCount == 1)
        #expect(inputAccessProvider.accesses[1].stopCount == 0)
        #expect(viewModel.selectedDVD?.name == "SECOND")
    }

    /// A drive that has to spin up first mustn't hold up the window.
    @Test func aChosenDiscIsReadOffTheMainThread() async throws {
        let dvdURL = try makeDVDDirectory(named: "MOVIE")
        defer { try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent()) }

        let fileManager = RipTestSupport.MainThreadWatchingFileManager()
        let viewModel = RipTestSupport.makeViewModel(
            fileManager: fileManager,
            appSettings: try RipTestSupport.makeTestAppSettings()
        )

        #expect(await viewModel.chooseDVD(at: dvdURL) == .selected)
        #expect(fileManager.callCount == 1)
        #expect(fileManager.mainThreadCallCount == 0)
    }

    @Test func theDiscChosenLastIsUsed() async throws {
        let slowDVDURL = try makeDVDDirectory(named: "SLOW")
        let dvdURL = try makeDVDDirectory(named: "MOVIE")
        defer {
            try? FileManager.default.removeItem(at: slowDVDURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
        }

        let fileManager = RipTestSupport.SlowDriveFileManager(slowDrive: slowDVDURL)
        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            fileManager: fileManager,
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: try RipTestSupport.makeTestAppSettings()
        )
        let slowSelection = Task { await viewModel.chooseDVD(at: slowDVDURL) }
        await RipTestSupport.waitUntil { fileManager.isWaitingForDrive }

        #expect(await viewModel.chooseDVD(at: dvdURL) == .selected)
        fileManager.finishWaitingForDrive()

        #expect(await slowSelection.value == .ignored)
        #expect(viewModel.selectedDVD?.name == "MOVIE")
        #expect(inputAccessProvider.accesses.map(\.url) == [slowDVDURL, dvdURL])
        #expect(inputAccessProvider.accesses.map(\.stopCount) == [1, 0])
    }

    /// A rip of the last disc can be over before a slow drive has answered.
    @Test func aRipOfTheLastDiscKeepsItSelected() async throws {
        let slowDVDURL = try makeDVDDirectory(named: "SLOW")
        defer { try? FileManager.default.removeItem(at: slowDVDURL.deletingLastPathComponent()) }
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let fileManager = RipTestSupport.SlowDriveFileManager(slowDrive: slowDVDURL)
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 5, writesOutput: false),
            fileManager: fileManager
        )
        let slowSelection = Task { await viewModel.chooseDVD(at: slowDVDURL) }
        await RipTestSupport.waitUntil { fileManager.isWaitingForDrive }

        await viewModel.startRip { _ in }
        fileManager.finishWaitingForDrive()

        #expect(await slowSelection.value == .ignored)
        #expect(viewModel.selectedDVD == testEnvironment.dvd)
        #expect(viewModel.failureMessage != nil)
        #expect(viewModel.commandAvailability.canRevealLog)
    }

    /// The answer about a disc can come once it's out of the drive.
    @Test(arguments: [true, false])
    func aDiscRemovedBeforeItsAnswerIsNotChosen(isItsOwnDrive: Bool) async throws {
        let dvdURL = try makeDVDDirectory(named: "MOVIE")
        let slowDVDURL = try makeDVDDirectory(named: "SLOW")
        let otherDriveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: slowDVDURL.deletingLastPathComponent())
        }

        let fileManager = RipTestSupport.SlowDriveFileManager(slowDrive: slowDVDURL)
        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            fileManager: fileManager,
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: try RipTestSupport.makeTestAppSettings()
        )
        #expect(await viewModel.chooseDVD(at: dvdURL) == .selected)
        let slowSelection = Task { await viewModel.chooseDVD(at: slowDVDURL) }
        await RipTestSupport.waitUntil { fileManager.isWaitingForDrive }

        viewModel.volumeDidUnmount(at: isItsOwnDrive ? slowDVDURL : otherDriveURL)
        fileManager.finishWaitingForDrive()

        #expect(await slowSelection.value == (isItsOwnDrive ? .ignored : .selected))
        #expect(viewModel.selectedDVD?.name == (isItsOwnDrive ? "MOVIE" : "SLOW"))
        #expect(inputAccessProvider.accesses.map(\.stopCount) == (isItsOwnDrive ? [0, 1] : [1, 0]))
    }

    /// A disc and a disc image are each a volume of their own.
    @Test(arguments: [("/", true), ("/System/Library", false)])
    func onlyAWholeVolumeCanBeEjected(path: String, isEjectable: Bool) throws {
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let dvd = try #require(DVDVolume.find(at: url, using: DVDEverywhereFileManager()))

        #expect(dvd.isEjectable == isEjectable)
    }

    @Test func aRemovedDiscIsNoLongerOffered() async throws {
        let driveURL = try makeDVDDirectory(named: "MOVIE").deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: driveURL) }

        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: try RipTestSupport.makeTestAppSettings()
        )
        #expect(await viewModel.chooseDVD(at: driveURL.appendingPathComponent("MOVIE", isDirectory: true)) == .selected)

        viewModel.volumeDidUnmount(at: URL(fileURLWithPath: "\(driveURL.path) 2", isDirectory: true))
        #expect(viewModel.commandAvailability.canRip)

        viewModel.volumeDidUnmount(at: driveURL)
        #expect(!viewModel.hasSelectedDVD)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(viewModel.commandAvailability.canChooseDVD)
        #expect(inputAccessProvider.accesses.map(\.stopCount) == [1])
    }

    @Test func logsGoInTheUsersLibrary() {
        let expectedURL = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("SwiftRip", isDirectory: true)

        #expect(RipEnvironment.production.logDirectoryURL.path == expectedURL.path)
    }

    private func makeDVDDirectory(named name: String) throws -> URL {
        let dvdURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
        let videoTSURL = dvdURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        try FileManager.default.createDirectory(at: videoTSURL, withIntermediateDirectories: true)
        return dvdURL
    }
}

/// Finds a movie wherever it's asked to look.
private nonisolated final class DVDEverywhereFileManager: FileManager, @unchecked Sendable {
    override func fileExists(atPath path: String, isDirectory: UnsafeMutablePointer<ObjCBool>?) -> Bool {
        isDirectory?.pointee = true
        return true
    }
}
