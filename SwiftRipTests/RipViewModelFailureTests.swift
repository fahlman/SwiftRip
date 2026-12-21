//
//  RipViewModelFailureTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipViewModelFailureTests {

    @Test func successfulExitWithoutOutputFileFailsRip() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: false),
            ripNotifier: ripNotifier
        )

        await viewModel.startRip { _ in }

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)
        let expectedMessage = AppStrings.outputFileMissing(testEnvironment.outputURL.path)

        #expect(viewModel.primaryAction == .rip)
        #expect(viewModel.statusMessage.contains(expectedMessage))
        #expect(ripNotifier.failedOutputURLs == [testEnvironment.outputURL])
        #expect(ripNotifier.failureMessages == [expectedMessage])
        #expect(logText.contains("SwiftRip: Output validation failed"))
        #expect(logText.contains(expectedMessage))
        #expect(logText.contains("Outcome: Failed"))
        #expect(logText.contains("Exit code: 0"))
    }

    /// HandBrake left no file, but another app has put one at the movie's name.
    @Test(arguments: [0, 3] as [Int32])
    func anotherAppsFileIsNotMistakenForTheMovie(_ exitCode: Int32) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ExitedBeforeStopHandBrakeRunner(exitCode: exitCode, writesOutput: false)
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.hasExited }

        try "another app's file".write(to: testEnvironment.outputURL, atomically: true, encoding: .utf8)
        viewModel.cancelRip()
        await ripTask.value

        #expect(viewModel.primaryAction == .rip)
        #expect(viewModel.movieURL == nil)
        #expect(!viewModel.commandAvailability.canRevealOutput)
        #expect(try String(contentsOf: testEnvironment.outputURL, encoding: .utf8) == "another app's file")
        #expect(testEnvironment.outputPaths == ["Movie.m4v"])
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains(AppStrings.outputFileMissing(testEnvironment.outputURL.path)))
        #expect(!logText.contains("preserved for inspection"))
    }

    /// Not being able to read a file isn't the same as it not being there.
    @Test(arguments: [0, 3] as [Int32])
    func anUnreadableMovieIsKept(_ exitCode: Int32) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: exitCode, writesOutput: true),
            fileManager: RipTestSupport.UnreadableOnceFileManager()
        )
        await viewModel.startRip { _ in }

        #expect(try String(contentsOf: testEnvironment.outputURL, encoding: .utf8) == "partial-or-complete output")
        #expect(testEnvironment.outputPaths == ["Movie.m4v"])
        #expect(viewModel.primaryAction == .rip)
        #expect(viewModel.movieURL == testEnvironment.outputURL)
        #expect(viewModel.commandAvailability.canRevealOutput)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(!logText.contains("no output file was created"))
    }

    @Test(arguments: [0, 3] as [Int32])
    func aMovieThatCannotBeMovedIsKeptAndReported(_ exitCode: Int32) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ExitedBeforeStopHandBrakeRunner(exitCode: exitCode)
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.hasExited }
        let workingMovieURL = try #require(runner.outputURL)

        let rootPath = testEnvironment.rootURL.path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: rootPath)
        viewModel.cancelRip()
        await ripTask.value
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rootPath)

        #expect(try String(contentsOf: workingMovieURL, encoding: .utf8) == "finished output")
        #expect(viewModel.movieURL?.path == workingMovieURL.path)
        #expect(viewModel.commandAvailability.canRevealOutput)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains(AppStrings.ripLogCouldNotMoveOutputFile("")))
        #expect(logText.contains(
            exitCode == 0
                ? AppStrings.ripLogCompletedOutputProtected(workingMovieURL.path)
                : AppStrings.ripLogOutputPreserved(workingMovieURL.path)
        ))
    }

    @Test func failedRipKeepsOutputFileForInspection() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 4,
            writesOutput: true
        )
        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            ripNotifier: ripNotifier
        )
        await viewModel.startRip { _ in }
        await RipTestSupport.waitUntil { viewModel.statusMessage.contains("HandBrakeCLI failed with exit code 4") }

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(FileManager.default.fileExists(atPath: testEnvironment.outputURL.path))
        #expect(ripNotifier.failedOutputURLs == [testEnvironment.outputURL])
        #expect(ripNotifier.failureExitCodes == [4])
        #expect(ripNotifier.failureNotificationEnabledValues == [true])
        #expect(viewModel.statusMessage.contains("HandBrakeCLI failed with exit code 4"))
        #expect(logText.contains("Outcome: Failed"))
        #expect(logText.contains("SwiftRip: Rip failed; output preserved for inspection"))
        #expect(logText.contains("Output preserved for inspection"))
        #expect(!viewModel.isEncoding)
    }

    @Test func failedRipLeavesOutputAndLogRevealableForRecovery() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 4,
            writesOutput: true
        )
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        await viewModel.startRip { _ in }

        #expect(FileManager.default.fileExists(atPath: testEnvironment.outputURL.path))
        #expect(viewModel.movieURL == testEnvironment.outputURL)
        #expect(viewModel.logFileURL != nil)
        #expect(viewModel.commandAvailability.canRevealOutput)
        #expect(viewModel.commandAvailability.canRevealLog)
        #expect(viewModel.statusMessage.contains("HandBrakeCLI failed with exit code 4"))
        #expect(viewModel.statusMessage.contains("Log saved to"))
        #expect(viewModel.primaryAction == .rip)
    }

    @Test func failedRipDoesNotAutoEjectDVD() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = RipTestSupport.makeTestAppSettings()
        appSettings.shouldAutoEjectAfterSuccessfulRip = true
        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 4,
            writesOutput: true
        )
        let dvdDeviceEjector = RipTestSupport.RecordingDVDDeviceEjector()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            appSettings: appSettings,
            dvdDeviceEjector: dvdDeviceEjector
        )

        await viewModel.startRip { _ in }

        #expect(dvdDeviceEjector.ejectedURLs.isEmpty)
        #expect(viewModel.primaryAction == .rip)
    }

    @Test func failedRipUsesDisabledNotificationPreference() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = RipTestSupport.makeTestAppSettings()
        appSettings.isCompletionNotificationEnabled = false
        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 4,
            writesOutput: true
        )
        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            appSettings: appSettings,
            ripNotifier: ripNotifier
        )

        await viewModel.startRip { _ in }

        #expect(ripNotifier.failedOutputURLs == [testEnvironment.outputURL])
        #expect(ripNotifier.failureExitCodes == [4])
        #expect(ripNotifier.failureNotificationEnabledValues == [false])
    }
}
