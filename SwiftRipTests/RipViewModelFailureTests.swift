//
//  RipViewModelFailureTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipViewModelFailureTests {

    /// A second request can arrive before the first has changed the window from
    /// the last failure. It started nothing, so it has nothing to report.
    @Test func onlyTheRequestThatStartedARipReportsItsFailure() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 4, writesOutput: false)
        )
        let firstResult = await viewModel.startRip { _ in }
        #expect(firstResult == .failed(message: viewModel.statusMessage))

        let retry = Task { await viewModel.startRip { _ in } }
        let ignoredRequest = Task {
            #expect(viewModel.commandAvailability.canRip)
            #expect(viewModel.failureMessage != nil)
            return await viewModel.startRip { _ in }
        }

        #expect(await ignoredRequest.value == .ignored)
        #expect(await retry.value == .failed(message: viewModel.statusMessage))
    }

    @Test func failureSaysTheLogCouldNotBeWritten() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        try "a file, not a folder".write(to: testEnvironment.logDirectory, atomically: true, encoding: .utf8)

        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 4, writesOutput: false)
        )
        guard case .failed(let message) = await viewModel.startRip(revealOutput: { _ in }) else {
            Issue.record("Expected the rip to fail")
            return
        }

        #expect(message.hasPrefix("\(AppStrings.handBrakeFailed(exitCode: 4)) \(AppStrings.couldNotWriteLog(""))"))
        #expect(!message.contains("Log saved"))
    }

    /// Writing can fail partway through, such as on a full disk, and then work.
    @Test func logWriterKeepsReportingItsFirstFailure() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let log = RipSession(
            input: testEnvironment.dvd,
            outputURL: testEnvironment.outputURL,
            arguments: [],
            logDirectoryURL: testEnvironment.logDirectory,
            executablePath: "",
            libdvdcssPath: "",
            presetURL: testEnvironment.configuration.presetURL
        ).log
        let writer = FileRipLogWriter()
        #expect(await writer.start(log: log) == nil)
        #expect(await writer.append("one") == nil)

        try FileManager.default.removeItem(at: log.url)
        #expect(await writer.append("two") != nil)

        try "".write(to: log.url, atomically: true, encoding: .utf8)
        #expect(await writer.append("three") != nil)
        #expect(try String(contentsOf: log.url, encoding: .utf8) == "three")
    }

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
        #expect(viewModel.failureMessage?.contains(expectedMessage) == true)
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
        let ripTask = Task<Void, Never> {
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
