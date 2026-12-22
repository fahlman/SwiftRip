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
        let firstMessage = try #require(viewModel.failureMessage)
        #expect(firstResult == .failed(message: firstMessage))

        let retry = Task { await viewModel.startRip { _ in } }
        let ignoredRequest = Task {
            #expect(viewModel.commandAvailability.canRip)
            #expect(viewModel.failureMessage != nil)
            return await viewModel.startRip { _ in }
        }

        #expect(await ignoredRequest.value == .ignored)
        let retryResult = await retry.value
        let retryMessage = try #require(viewModel.failureMessage)
        #expect(retryResult == .failed(message: retryMessage))
    }

    /// People can act on a reason, but not on HandBrake's exit code. That's in the log.
    /// One code can have several reasons, so a reason needs HandBrake's own message.
    @Test(arguments: [
        (2, "No title found.\n", AppStrings.noMovieFound),
        (2, "No main feature title found.\n", AppStrings.noMovieFound),
        (2, "ERROR: Invalid video decoder: codec 3, param 0\n", AppStrings.ripNotCompleted),
        (5, "", AppStrings.unreadableDVD),
        (4, writeError("No space left on device"), AppStrings.outputDriveFull),
        (4, writeError("Input/output error"), AppStrings.ripNotCompleted),
        (4, "[11:35:06]   + /Volumes/\(writeError("No space left on device"))", AppStrings.ripNotCompleted),
        (3, "", AppStrings.ripNotCompleted),
        // A crash.
        (139, "", AppStrings.ripNotCompleted)
    ] as [(Int32, String, String)])
    func aFailureGivesItsReason(exitCode: Int32, line: String, reason: String) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ScriptedHandBrakeRunner()
        if !line.isEmpty {
            runner.print(line, to: .standardError)
        }
        runner.exit(code: exitCode)
        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            ripNotifier: ripNotifier
        )
        await viewModel.startRip { _ in }

        let message = try #require(viewModel.failureMessage)
        #expect(message.hasPrefix(reason))
        #expect(!message.contains("exit code"))
        #expect(ripNotifier.failureMessages == [reason])
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains("Exit code: \(exitCode)"))
    }

    private nonisolated static func writeError(_ error: String) -> String {
        "ERROR: avformatMux: track 0, av_interleaved_write_frame failed with error '\(error)'\n"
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

        #expect(message.hasPrefix("\(AppStrings.ripNotCompleted) \(AppStrings.couldNotWriteLog(""))"))
        #expect(!message.contains("Log saved"))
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

        #expect(viewModel.commandAvailability.canRip)
        #expect(viewModel.failureMessage?.contains(expectedMessage) == true)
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

        #expect(viewModel.commandAvailability.canRip)
        #expect(viewModel.movieURL == nil)
        #expect(!viewModel.commandAvailability.canRevealOutput)
        #expect(try String(contentsOf: testEnvironment.outputURL, encoding: .utf8) == "another app's file")
        #expect(testEnvironment.outputPaths == ["Movie.m4v"])
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains(AppStrings.outputFileMissing(testEnvironment.outputURL.path)))
        #expect(!logText.contains("preserved for inspection"))
    }

    /// HandBrake never launched, so a file where it would have written isn't a movie
    /// this rip made.
    @Test(arguments: [false, true])
    func aFailedLaunchMovesNoFiles(_ findsAnotherAppsFile: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.NeverLaunchedHandBrakeRunner(
            outcome: .launchFailed,
            findsAnotherAppsFile: findsAnotherAppsFile
        )
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.outputURL != nil }
        let workingMovieURL = try #require(runner.outputURL)
        viewModel.cancelRip()
        await ripTask.value

        #expect(!FileManager.default.fileExists(atPath: testEnvironment.outputURL.path))
        if findsAnotherAppsFile {
            #expect(try String(contentsOf: workingMovieURL, encoding: .utf8) == "another app's file")
        } else {
            #expect(testEnvironment.outputPaths.isEmpty)
        }
        #expect(viewModel.commandAvailability.canRip)
        #expect(!viewModel.commandAvailability.canRevealOutput)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains("Outcome: Failed"))
        #expect(!logText.contains("preserved for inspection"))
    }

    enum PlacementProblem: CaseIterable {
        /// The movie can't be read, once.
        case unreadableMovie
        /// Nothing can be added to the output folder.
        case lockedOutputFolder
        /// The working folder isn't where it was, as when its drive is unplugged.
        case missingWorkingFolder
    }

    /// Each of these can happen to a finished movie, so none may lose it, call it
    /// missing or call the rip done. The user hears where it is.
    @Test(arguments: PlacementProblem.allCases, [0, 3] as [Int32])
    func aMovieThatCannotBeMovedIsKeptAndReported(
        _ problem: PlacementProblem,
        _ exitCode: Int32
    ) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = testEnvironment.appSettings
        appSettings.shouldAutoEjectAfterSuccessfulRip = true
        let dvdDeviceEjector = RipTestSupport.RecordingDVDDeviceEjector()
        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let runner = RipTestSupport.ExitedBeforeStopHandBrakeRunner(exitCode: exitCode)
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            fileManager: problem == .unreadableMovie ? RipTestSupport.UnreadableOnceFileManager() : .default,
            ripNotifier: ripNotifier,
            dvdDeviceEjector: dvdDeviceEjector
        )
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.hasExited }
        let workingMovieURL = try #require(runner.outputURL)
        let workingFolderURL = workingMovieURL.deletingLastPathComponent()
        let movedFolderURL = testEnvironment.rootURL.appendingPathComponent("Moved", isDirectory: true)

        let rootPath = testEnvironment.rootURL.path
        switch problem {
        case .unreadableMovie:
            break
        case .lockedOutputFolder:
            // In these tests the log's folder is in here too, and it can still be
            // missing when HandBrake exits.
            await RipTestSupport.waitUntil { viewModel.logFileURL != nil }
            try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: rootPath)
        case .missingWorkingFolder:
            try FileManager.default.moveItem(at: workingFolderURL, to: movedFolderURL)
        }
        viewModel.cancelRip()
        await ripTask.value
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: rootPath)
        if problem == .missingWorkingFolder {
            try FileManager.default.moveItem(at: movedFolderURL, to: workingFolderURL)
        }

        #expect(try String(contentsOf: workingMovieURL, encoding: .utf8) == "finished output")
        #expect(!FileManager.default.fileExists(atPath: testEnvironment.outputURL.path))
        #expect(viewModel.movieURL?.path == workingMovieURL.path)
        #expect(viewModel.commandAvailability.canRevealOutput)
        #expect(viewModel.commandAvailability.canRip)
        #expect(dvdDeviceEjector.ejectedURLs.isEmpty)

        let message = AppStrings.movieNotMoved(path: workingMovieURL.path, errorDescription: "")
        #expect(viewModel.failureMessage?.contains(message) == true)
        #expect(ripNotifier.failureMessages.count == 1)
        #expect(ripNotifier.failureMessages.first?.contains(
            exitCode == 0
                ? message
                : AppStrings.ripNotCompleted
        ) == true)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains(message))
        #expect(logText.contains("Outcome: Failed"))
        #expect(!logText.contains("no output file was created"))
    }

    /// A second log can begin in the same second as the first, as when a rip fails at
    /// once and is tried again.
    @Test func aRetryKeepsTheFirstLog() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 4, writesOutput: true)
        )
        await viewModel.startRip { _ in }
        let firstLogURL = try #require(viewModel.logFileURL)
        let firstLogText = try String(contentsOf: firstLogURL, encoding: .utf8)
        await viewModel.startRip { _ in }

        #expect(viewModel.logFileURL != firstLogURL)
        #expect(try String(contentsOf: firstLogURL, encoding: .utf8) == firstLogText)
        #expect(testEnvironment.outputPaths == ["Movie (incomplete) 2.m4v", "Movie (incomplete).m4v"])
    }

    /// macOS can wait for the user before it says a notification can't be shown.
    @Test func aLateNotificationErrorGoesToItsOwnRipsLog() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 4, writesOutput: true),
            ripNotifier: ripNotifier
        )
        await viewModel.startRip { _ in }
        let firstLogURL = try #require(viewModel.logFileURL)
        await viewModel.startRip { _ in }
        let secondLogURL = try #require(viewModel.logFileURL)

        await ripNotifier.failureErrorLoggers[0]("Notifications are off.")

        #expect(try String(contentsOf: firstLogURL, encoding: .utf8).contains("Notifications are off."))
        #expect(try !String(contentsOf: secondLogURL, encoding: .utf8).contains("Notifications are off."))

        // By then, another file can have the log's name.
        try FileManager.default.removeItem(at: firstLogURL)
        try "another file".write(to: firstLogURL, atomically: true, encoding: .utf8)
        await ripNotifier.failureErrorLoggers[0]("Notifications are still off.")

        #expect(try String(contentsOf: firstLogURL, encoding: .utf8) == "another file")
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

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(testEnvironment.outputPaths == ["Movie (incomplete).m4v"])
        #expect(viewModel.failureMessage?.contains("The incomplete movie was saved as Movie (incomplete).m4v.") == true)
        #expect(ripNotifier.failureMessages == [AppStrings.ripNotCompleted])
        #expect(ripNotifier.failureNotificationEnabledValues == [true])
        #expect(viewModel.failureMessage?.contains(AppStrings.ripNotCompleted) == true)
        #expect(logText.contains("Outcome: Failed"))
        #expect(logText.contains("SwiftRip: Rip failed; output preserved for inspection"))
        #expect(logText.contains("Output preserved for inspection"))
        #expect(!viewModel.isEncoding)
    }

    /// The next try gets the movie's own name, as if the first had never been.
    @Test func aRetryAfterAFailureGetsTheFinishedName() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let failing = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 5, writesOutput: true)
        )
        await failing.startRip { _ in }
        let retry = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: true)
        )
        #expect(await retry.startRip { _ in } == .ended)

        #expect(retry.movieURL == testEnvironment.outputURL)
        #expect(testEnvironment.outputPaths == ["Movie (incomplete).m4v", "Movie.m4v"])
    }

    @Test func anEmptyMovieIsNotAFinishedOne() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ScriptedHandBrakeRunner(movie: "")
        runner.exit(code: 0)
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        await viewModel.startRip { _ in }

        let incompleteURL = OutputURLResolver.incompleteURL(for: testEnvironment.outputURL)
        #expect(viewModel.failureMessage?.contains(AppStrings.outputFileEmpty(incompleteURL.path)) == true)
        #expect(testEnvironment.outputPaths == ["Movie (incomplete).m4v"])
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

        let incompleteURL = OutputURLResolver.incompleteURL(for: testEnvironment.outputURL)
        #expect(FileManager.default.fileExists(atPath: incompleteURL.path))
        #expect(viewModel.movieURL == incompleteURL)
        #expect(viewModel.logFileURL != nil)
        #expect(viewModel.commandAvailability.canRevealOutput)
        #expect(viewModel.commandAvailability.canRevealLog)
        #expect(viewModel.failureMessage?.contains(AppStrings.ripNotCompleted) == true)
        #expect(viewModel.failureMessage?.contains("Log saved to") == true)
        #expect(viewModel.commandAvailability.canRip)
    }

    @Test func failedRipDoesNotAutoEjectDVD() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = testEnvironment.appSettings
        appSettings.shouldAutoEjectAfterSuccessfulRip = true
        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 4,
            writesOutput: true
        )
        let dvdDeviceEjector = RipTestSupport.RecordingDVDDeviceEjector()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            dvdDeviceEjector: dvdDeviceEjector
        )

        await viewModel.startRip { _ in }

        #expect(dvdDeviceEjector.ejectedURLs.isEmpty)
        #expect(viewModel.commandAvailability.canRip)
    }

    @Test func failedRipUsesDisabledNotificationPreference() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = testEnvironment.appSettings
        appSettings.isCompletionNotificationEnabled = false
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

        #expect(ripNotifier.failureMessages == [AppStrings.ripNotCompleted])
        #expect(ripNotifier.failureNotificationEnabledValues == [false])
    }
}
