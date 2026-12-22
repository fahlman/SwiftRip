//
//  RipViewModelPreflightTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipViewModelPreflightTests {

    @Test func missingHandBrakeWritesLogFile() async throws {
        let testDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let logDirectory = testDirectory.appendingPathComponent("Logs", isDirectory: true)
        let outputDirectory = testDirectory.appendingPathComponent("Output", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: testDirectory)
        }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let appSettings = try RipTestSupport.makeTestAppSettings()
        try appSettings.setOutputDirectory(outputDirectory)
        let viewModel = RipTestSupport.makeViewModel(
            configuration: RipConfiguration(
                handBrakeCLIPath: "/missing/\(RipConfiguration.handBrakeCLIExecutableName)",
                libdvdcssPath: "/missing/\(RipConfiguration.libdvdcssLibraryName)",
                presetURL: URL(fileURLWithPath: "/missing/\(RipConfiguration.presetResourceName).\(RipConfiguration.presetFileExtension)")
            ),
            fileManager: .default,
            handBrakeRunner: ProcessHandBrakeRunner(),
            appSettings: appSettings,
            logDirectoryURL: logDirectory
        )
        viewModel.selectDVD(DVDVolume(id: "/Volumes/MY_MOVIE", name: "MY_MOVIE", path: "/Volumes/MY_MOVIE"))

        await viewModel.startRip { _ in }

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(viewModel.failureMessage?.contains("HandBrakeCLI was not found") == true)
        #expect(logURL.deletingLastPathComponent() == logDirectory)
        #expect(logText.contains("SwiftRip Log"))
        #expect(logText.contains("Started:"))
        #expect(logText.contains("HandBrakeCLI:"))
        #expect(logText.contains("libdvdcss:"))
        #expect(logText.contains("Preset:"))
        #expect(logText.contains("HandBrakeCLI was not found"))
        #expect(logText.contains("Outcome: Preflight failed"))
        #expect(logText.contains("Finished:"))
        #expect(logText.contains("Elapsed:"))
    }

    @Test func missingLibdvdcssWritesLogFile() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        try FileManager.default.removeItem(atPath: testEnvironment.configuration.libdvdcssPath)

        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: false)
        )

        await viewModel.startRip { _ in }

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(logText.contains("libdvdcss.2.dylib was not found"))
        #expect(logText.contains("Outcome: Preflight failed"))
        #expect(viewModel.failureMessage?.contains("libdvdcss.2.dylib was not found") == true)
        #expect(!viewModel.isEncoding)
    }

    @Test func missingPresetWritesLogFile() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        try FileManager.default.removeItem(at: testEnvironment.configuration.presetURL)

        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: false)
        )

        await viewModel.startRip { _ in }

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(logText.contains("SwiftRip preset was not found"))
        #expect(logText.contains("Outcome: Preflight failed"))
        #expect(viewModel.failureMessage?.contains("SwiftRip preset was not found") == true)
        #expect(!viewModel.isEncoding)
    }

    /// macOS may not have said so yet, and never does for a deleted DVD folder. The log
    /// is still there to look at.
    @Test func aMissingDiscStopsTheRipAndIsNoLongerOffered() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        try FileManager.default.removeItem(at: testEnvironment.dvd.url)

        let runner = RipTestSupport.RecordingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        await viewModel.startRip { _ in }

        #expect(runner.runCount == 0)
        #expect(viewModel.failureMessage?.hasPrefix(AppStrings.dvdNoLongerAvailable) == true)
        #expect(testEnvironment.outputPaths.isEmpty)
        #expect(!viewModel.hasSelectedDVD)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(viewModel.commandAvailability.canRevealLog)
    }

    /// Getting ready can take a while on a slow drive, and HandBrake launches a moment
    /// after that. Another disc can be in the drive by then. Its place looks the same, but
    /// nobody chose it.
    @Test(arguments: [true, false], [true, false])
    func aDiscSwappedBeforeHandBrakeLaunchesIsNotRipped(isGettingReady: Bool, isItsOwnDrive: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let slowFolder = testEnvironment.rootURL.appendingPathComponent("Slow", isDirectory: true)
        try FileManager.default.createDirectory(at: slowFolder, withIntermediateDirectories: false)
        try testEnvironment.appSettings.setOutputDirectory(slowFolder)

        let fileManager = RipTestSupport.SlowDriveFileManager(slowDrive: slowFolder)
        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let runner = RipTestSupport.HeldHandBrakeRunner()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            fileManager: fileManager,
            handBrakeRunner: runner,
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: testEnvironment.appSettings,
            logDirectoryURL: testEnvironment.logDirectory
        )
        #expect(await viewModel.chooseDVD(at: testEnvironment.dvd.url) == .selected)
        let ripTask = Task { await viewModel.startRip { _ in } }
        await RipTestSupport.waitUntil { fileManager.isWaitingForDrive }
        if !isGettingReady {
            fileManager.finishWaitingForDrive()
            await RipTestSupport.waitUntil { runner.isHolding }
        }

        // The folder is still there, as another disc's would be.
        let otherDrive = testEnvironment.rootURL.appendingPathComponent("Other", isDirectory: true)
        viewModel.volumeDidUnmount(at: isItsOwnDrive ? testEnvironment.dvd.url : otherDrive)
        fileManager.finishWaitingForDrive()
        runner.letGo()
        let result = await ripTask.value

        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains("launched") == !isItsOwnDrive)
        #expect(try FileManager.default.contentsOfDirectory(atPath: slowFolder.path) == (isItsOwnDrive ? [] : ["Movie.m4v"]))
        #expect(viewModel.hasSelectedDVD == !isItsOwnDrive)
        #expect(inputAccessProvider.accesses.map(\.stopCount) == [1])
        if isItsOwnDrive {
            let message = try #require(viewModel.failureMessage)
            #expect(message.hasPrefix(AppStrings.dvdNoLongerAvailable))
            #expect(result == .failed(message: message))
        } else {
            #expect(result == .ended)
        }
    }

    /// Looking for the disc can take a while too. Someone who stops and takes it out
    /// meanwhile knows why there's no movie. macOS reports a volume that's gone, but not
    /// a DVD folder that was deleted.
    @Test(arguments: [true, false], [true, false])
    func aStopCountsMoreThanADiscThatIsThenGone(isStopped: Bool, isRemovalReported: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let outputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let appSettings = AppSettings(
            userDefaults: try TestUserDefaults.make(),
            fileManager: .default,
            bookmarks: RipTestSupport.PathBookmarks(),
            accessProvider: outputAccessProvider
        )
        try appSettings.setOutputDirectory(testEnvironment.rootURL)

        let fileManager = RipTestSupport.SlowDriveFileManager(slowDrive: testEnvironment.dvd.url)
        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let runner = RipTestSupport.RecordingHandBrakeRunner()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            fileManager: fileManager,
            handBrakeRunner: runner,
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: appSettings,
            logDirectoryURL: testEnvironment.logDirectory
        )
        fileManager.finishWaitingForDrive()
        #expect(await viewModel.chooseDVD(at: testEnvironment.dvd.url) == .selected)
        fileManager.fallAsleep()
        let ripTask = Task { await viewModel.startRip { _ in } }
        await RipTestSupport.waitUntil { fileManager.isWaitingForDrive }

        if isStopped {
            viewModel.cancelRip()
        }
        try FileManager.default.removeItem(at: testEnvironment.dvd.url)
        if isRemovalReported {
            viewModel.volumeDidUnmount(at: testEnvironment.dvd.url)
        }
        fileManager.finishWaitingForDrive()
        let result = await ripTask.value

        #expect(runner.runCount == 0)
        #expect(testEnvironment.outputPaths.isEmpty)
        #expect(!viewModel.hasSelectedDVD)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(inputAccessProvider.accesses.map(\.stopCount) == [1])
        #expect(outputAccessProvider.accesses.map(\.stopCount) == [1])
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        if isStopped {
            #expect(result == .ended)
            #expect(viewModel.failureMessage == nil)
            #expect(logText.contains("Outcome: Canceled"))
        } else {
            let message = try #require(viewModel.failureMessage)
            #expect(message.hasPrefix(AppStrings.dvdNoLongerAvailable))
            #expect(result == .failed(message: message))
            #expect(logText.contains("Outcome: Preflight failed"))
        }
    }

    /// The rip fails because of it, and that still has to be said.
    @Test func aDiscRemovedDuringARipIsNotOfferedAfterIt() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let runner = RipTestSupport.ScriptedHandBrakeRunner()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            handBrakeRunner: runner,
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: testEnvironment.appSettings,
            logDirectoryURL: testEnvironment.logDirectory
        )
        #expect(await viewModel.chooseDVD(at: testEnvironment.dvd.url) == .selected)
        let ripTask = Task { await viewModel.startRip { _ in } }
        runner.print("Encoding: task 1 of 1, 50.00 %\n")
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        viewModel.volumeDidUnmount(at: testEnvironment.dvd.url)
        #expect(viewModel.hasSelectedDVD)
        #expect(inputAccessProvider.accesses.map(\.stopCount) == [0])

        runner.exit(code: 5)
        let result = await ripTask.value
        let message = try #require(viewModel.failureMessage)
        #expect(message.hasPrefix(AppStrings.unreadableDVD))
        #expect(result == .failed(message: message))
        #expect(!viewModel.hasSelectedDVD)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(viewModel.commandAvailability.canRevealLog)
        #expect(inputAccessProvider.accesses.map(\.stopCount) == [1])
    }

    @Test func unwritableOutputDirectoryStopsTheRip() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let fileManager = FileManager.default
        let lockedDirectory = testEnvironment.rootURL.appendingPathComponent("Locked", isDirectory: true)
        try fileManager.createDirectory(
            at: lockedDirectory,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o555]
        )
        let runner = RipTestSupport.RecordingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        try viewModel.setOutputDirectory(lockedDirectory)

        await viewModel.startRip { _ in }

        #expect(runner.runCount == 0)
        #expect(viewModel.failureMessage?.contains(
            AppStrings.outputDirectoryNotWritable(lockedDirectory.path, errorDescription: "")
        ) == true)
        #expect(!viewModel.commandAvailability.canRevealOutput)
    }

    @Test func preflightFailureDoesNotNotify() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        try FileManager.default.removeItem(atPath: testEnvironment.configuration.handBrakeCLIPath)

        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: false),
            ripNotifier: ripNotifier
        )

        await viewModel.startRip { _ in }

        #expect(ripNotifier.completedOutputURLs.isEmpty)
        #expect(ripNotifier.failureMessages.isEmpty)
        #expect(viewModel.failureMessage?.contains("HandBrakeCLI was not found") == true)
    }
}
