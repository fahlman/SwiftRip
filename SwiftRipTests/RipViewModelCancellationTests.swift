//
//  RipViewModelCancellationTests.swift
//  SwiftRipTests
//

import AppKit
import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipViewModelCancellationTests {
    /// What was true each time the app was told to quit.
    private final class QuitRecorder {
        var replies: [NSApplication.TerminateReply] = []
        var hadHandBrakeExited: [Bool] = []
        var wasFileLeft: [Bool] = []
    }

    @Test func liveLogIsWrittenDuringActiveRip() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.WaitingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)

        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }

        await RipTestSupport.waitUntil {
            guard let logFileURL = viewModel.logFileURL else { return false }
            guard let logText = try? String(contentsOf: logFileURL, encoding: .utf8) else { return false }
            return logText.contains("Encoding: task 1 of 1, 1.00 %")
        }

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(logText.contains("SwiftRip: Started ripping Movie"))
        #expect(logText.contains("Encoding: task 1 of 1, 1.00 %"))
        #expect(viewModel.commandAvailability.canRevealLog)

        viewModel.cancelRip()
        await ripTask.value
    }

    @Test func chooseDVDDuringActiveRipIsIgnored() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let otherDVDURL = testEnvironment.rootURL.appendingPathComponent("Other", isDirectory: true)
        try FileManager.default.createDirectory(
            at: otherDVDURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true),
            withIntermediateDirectories: true
        )

        let runner = RipTestSupport.WaitingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let originalDVD = viewModel.selectedDVD
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }

        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }
        let selection = await viewModel.chooseDVD(at: otherDVDURL)

        #expect(selection == .ignored)
        #expect(!viewModel.commandAvailability.canChooseDVD)
        #expect(viewModel.selectedDVD == originalDVD)

        viewModel.cancelRip()
        await ripTask.value
    }

    /// A second rip would wait for good, so this has a time limit.
    @Test(.timeLimit(.minutes(1)))
    func doubleStartDoesNotLaunchSecondRip() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.WaitingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.runCount == 1 }

        #expect(await viewModel.startRip { _ in } == .ignored)
        #expect(runner.runCount == 1)

        viewModel.cancelRip()
        await ripTask.value
    }

    @Test func cancelRipDeletesIncompleteOutputFile() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.WaitingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }
        #expect(viewModel.commandAvailability.canStop)
        viewModel.cancelRip()
        await ripTask.value

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(testEnvironment.outputPaths.isEmpty)
        #expect(logText.contains("Outcome: Canceled"))
        #expect(logText.contains("SwiftRip: User requested stop"))
        #expect(logText.contains("Deleted incomplete output file"))
        #expect(!viewModel.isEncoding)
    }

    @Test func cancelRipIsIdempotentWhileRunnerUnwinds() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.WaitingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        viewModel.cancelRip()
        viewModel.cancelRip()
        await ripTask.value

        #expect(testEnvironment.outputPaths.isEmpty)
        #expect(!viewModel.isEncoding)
    }

    @Test func cancelAfterSuccessfulRipDoesNotDeleteCompletedOutputFile() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 0,
            writesOutput: true
        )
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        await viewModel.startRip { _ in }
        viewModel.cancelRip()

        #expect(FileManager.default.fileExists(atPath: testEnvironment.outputURL.path))
        #expect(viewModel.commandAvailability.canEject)
    }

    /// HandBrake can still write its file after it's told to stop, so nothing is
    /// cleaned up, let go or reported as stopped until it has exited.
    @Test func stopCleansUpOnlyAfterHandBrakeExits() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.SlowToExitHandBrakeRunner()
        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            handBrakeRunner: runner,
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: testEnvironment.appSettings,
            logDirectoryURL: testEnvironment.logDirectory
        )
        #expect(await viewModel.chooseDVD(at: testEnvironment.dvd.url) == .selected)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        viewModel.cancelRip()
        #expect(viewModel.isStopping)
        let closeTask = Task {
            await viewModel.stopRipForWindowCloseOrAppQuit()
        }
        await RipTestSupport.waitUntil { runner.isStopping }
        #expect(!runner.hasExited)
        #expect(viewModel.isStopping)
        #expect(viewModel.isEncoding)
        #expect(!viewModel.commandAvailability.canStop)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(inputAccessProvider.accesses.first?.stopCount == 0)

        runner.finishExiting()
        await closeTask.value
        await ripTask.value

        #expect(runner.hasExited)
        #expect(!viewModel.isStopping)
        #expect(testEnvironment.outputPaths.isEmpty)
        #expect(inputAccessProvider.accesses.first?.stopCount == 1)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.components(separatedBy: "Outcome: Canceled").count == 2)
        #expect(logText.contains("Deleted incomplete output file"))

        // And the same disc can be ripped again.
        #expect(viewModel.commandAvailability.canRip)
        let retryTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.runCount == 2 }
        #expect(runner.runCount == 2)
        viewModel.cancelRip()
        await retryTask.value
    }

    /// HandBrake has exited, but its last output is still being read. Stop is too
    /// late to change how the rip ended, so its file must stay.
    @Test(arguments: [0, 3] as [Int32])
    func stopAfterHandBrakeExitsKeepsTheOutput(_ exitCode: Int32) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ExitedBeforeStopHandBrakeRunner(exitCode: exitCode)
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.hasExited }
        #expect(viewModel.commandAvailability.canStop)

        viewModel.cancelRip()
        await ripTask.value

        #expect(try String(contentsOf: #require(viewModel.movieURL), encoding: .utf8) == "finished output")
        #expect(testEnvironment.outputPaths == [exitCode == 0 ? "Movie.m4v" : "Movie (incomplete).m4v"])
        #expect(exitCode == 0 ? viewModel.commandAvailability.canEject : viewModel.commandAvailability.canRip)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains("Exit code: \(exitCode)"))
        #expect(!logText.contains("Outcome: Canceled"))
    }

    /// The rip had already failed when the user confirmed closing or quitting. An
    /// alert would hold up a window that's on its way out.
    @Test(arguments: [true, false])
    func failureIsReportedUnlessTheWindowIsClosing(_ isClosing: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ExitedBeforeStopHandBrakeRunner(exitCode: 3)
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.hasExited }

        if isClosing {
            await viewModel.stopRipForWindowCloseOrAppQuit()
        } else {
            viewModel.cancelRip()
        }

        let result = await ripTask.value
        let failureMessage = try #require(viewModel.failureMessage)
        #expect(result == (isClosing ? .ended : .failed(message: failureMessage)))
    }

    /// The movie's name was free when the rip began, but nothing reserves it. And
    /// without a launch, nothing where HandBrake would have written is this rip's.
    @Test(arguments: [false, true])
    func stopBeforeLaunchDeletesNoFiles(_ findsAnotherAppsFile: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.NeverLaunchedHandBrakeRunner(
            outcome: .stoppedBeforeLaunch,
            findsAnotherAppsFile: findsAnotherAppsFile
        )
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.outputURL != nil }
        let workingMovieURL = try #require(runner.outputURL)
        #expect(!viewModel.commandAvailability.canRevealOutput)

        try "another app's file".write(to: testEnvironment.outputURL, atomically: true, encoding: .utf8)
        viewModel.cancelRip()
        await ripTask.value

        #expect(try String(contentsOf: testEnvironment.outputURL, encoding: .utf8) == "another app's file")
        if findsAnotherAppsFile {
            #expect(try String(contentsOf: workingMovieURL, encoding: .utf8) == "another app's file")
        } else {
            #expect(testEnvironment.outputPaths == ["Movie.m4v"])
        }
        #expect(!viewModel.commandAvailability.canRevealOutput)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains("Outcome: Canceled"))
        #expect(!logText.contains("Deleted incomplete output file"))
    }

    /// HandBrake scans the disc before it writes anything, which leaves time for
    /// another app to take the name. Only this rip's own file may go.
    @Test(arguments: [false, true])
    func stopWhileHandBrakeRunsLeavesAnotherAppsFile(_ hasWrittenOutput: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.SlowToExitHandBrakeRunner(writesOutput: hasWrittenOutput)
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        try "another app's file".write(to: testEnvironment.outputURL, atomically: true, encoding: .utf8)
        viewModel.cancelRip()
        runner.finishExiting()
        await ripTask.value

        #expect(try String(contentsOf: testEnvironment.outputURL, encoding: .utf8) == "another app's file")
        #expect(testEnvironment.outputPaths == ["Movie.m4v"])
        #expect(!viewModel.commandAvailability.canRevealOutput)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains("Outcome: Canceled"))
        #expect(logText.contains("Deleted incomplete output file") == hasWrittenOutput)
    }

    /// The incomplete movie goes, but a file someone put beside it doesn't. Its
    /// folder stays for that file, and there's no movie left to reveal.
    @Test func stopDeletesOnlyTheIncompleteMovie() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.SlowToExitHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        let workingMovieURL = try #require(viewModel.movieURL)
        let otherURL = workingMovieURL.deletingLastPathComponent().appendingPathComponent("Notes.txt")
        try "someone's file".write(to: otherURL, atomically: true, encoding: .utf8)
        viewModel.cancelRip()
        runner.finishExiting()
        await ripTask.value

        #expect(try String(contentsOf: otherURL, encoding: .utf8) == "someone's file")
        #expect(!FileManager.default.fileExists(atPath: workingMovieURL.path))
        #expect(!viewModel.commandAvailability.canRevealOutput)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains(AppStrings.ripLogDeletedIncompleteOutputFile(workingMovieURL.path)))
        #expect(logText.contains(AppStrings.workingFolderNotRemoved(
            path: workingMovieURL.deletingLastPathComponent().path,
            errorDescription: ""
        )))
    }

    /// When it isn't certain what's there, the file stays and the user hears where.
    @Test func stopKeepsAndReportsAMovieItCannotCheck() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.SlowToExitHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            fileManager: RipTestSupport.UnreadableOnceFileManager()
        )
        let ripTask = Task {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }
        let workingMovieURL = try #require(viewModel.movieURL)

        viewModel.cancelRip()
        runner.finishExiting()
        let result = await ripTask.value

        #expect(try String(contentsOf: workingMovieURL, encoding: .utf8) == "late output")
        #expect(viewModel.movieURL == workingMovieURL)
        #expect(viewModel.commandAvailability.canRevealOutput)
        #expect(viewModel.commandAvailability.canRip)
        let message = AppStrings.incompleteMovieNotDeleted(path: workingMovieURL.path, errorDescription: "")
        let failureMessage = try #require(viewModel.failureMessage)
        #expect(failureMessage.contains(message))
        #expect(result == .failed(message: failureMessage))
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains(message))
        #expect(logText.contains("Outcome: Canceled"))
        #expect(!logText.contains("Deleted incomplete output file"))
    }

    /// Another disc can't take the place of the one being ripped. The rip still has
    /// to finish and say what became of its file.
    @Test func changesToDiscsDuringARipDoNotDropIt() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.WaitingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        viewModel.selectDVD(DVDVolume(id: "/other", name: "Other", path: "/other"))
        viewModel.volumeDidUnmount(at: testEnvironment.dvd.url)
        #expect(viewModel.selectedDVD == testEnvironment.dvd)
        #expect(viewModel.isEncoding)

        // A disc that went away meanwhile isn't offered again.
        viewModel.cancelRip()
        await ripTask.value
        #expect(!viewModel.hasSelectedDVD)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(testEnvironment.outputPaths.isEmpty)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains("Outcome: Canceled"))
    }

    /// A rip that ends by itself keeps its file, under the next free name.
    @Test(arguments: [0, 3] as [Int32])
    func finishedRipDoesNotReplaceAnotherAppsFile(_ exitCode: Int32) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ExitedBeforeStopHandBrakeRunner(exitCode: exitCode)
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { runner.hasExited }

        let takenURL = exitCode == 0
            ? testEnvironment.outputURL
            : OutputURLResolver.incompleteURL(for: testEnvironment.outputURL)
        try "another app's file".write(to: takenURL, atomically: true, encoding: .utf8)
        viewModel.cancelRip()
        await ripTask.value

        let movieName = takenURL.deletingPathExtension().lastPathComponent
        let numberedURL = testEnvironment.rootURL.appendingPathComponent("\(movieName) 2.m4v")
        #expect(try String(contentsOf: takenURL, encoding: .utf8) == "another app's file")
        #expect(try String(contentsOf: numberedURL, encoding: .utf8) == "finished output")
        #expect(testEnvironment.outputPaths == ["\(movieName) 2.m4v", "\(movieName).m4v"])
        #expect(viewModel.movieURL == numberedURL)
        let logText = try String(contentsOf: #require(viewModel.logFileURL), encoding: .utf8)
        #expect(logText.contains(
            exitCode == 0
                ? AppStrings.ripLogCompletedOutputProtected(numberedURL.path)
                : AppStrings.ripLogOutputPreserved(numberedURL.path)
        ))
    }

    /// Quit can come later, or as HandBrake launches, before the window has redrawn.
    /// Either way it asks first, and then waits for HandBrake's last output and exit.
    @Test(arguments: [true, false])
    func quitAsksAndThenWaitsForHandBrakeToExit(asItLaunches: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.SlowToExitHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let appDelegate = SwiftRipAppDelegate()
        let quits = QuitRecorder()
        let interruptionCoordinator = RipInterruptionCoordinator {
            quits.replies.append(appDelegate.applicationShouldTerminate(.shared))
            quits.hadHandBrakeExited.append(runner.hasExited)
            quits.wasFileLeft.append(!testEnvironment.outputPaths.isEmpty)
        }
        interruptionCoordinator.isRipActive = { viewModel.isEncoding }
        appDelegate.interruptionCoordinator = interruptionCoordinator

        let quitAndConfirm: @MainActor () -> Void = {
            quits.replies.append(appDelegate.applicationShouldTerminate(.shared))
            interruptionCoordinator.confirmPendingRequest {
                await viewModel.stopRipForWindowCloseOrAppQuit()
            }
        }
        if asItLaunches {
            runner.onLaunch = quitAndConfirm
        }
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        if !asItLaunches {
            await RipTestSupport.waitUntil { viewModel.progress.value > 0 }
            quitAndConfirm()
        }

        await RipTestSupport.waitUntil { runner.isStopping }
        #expect(quits.replies == [.terminateCancel])
        #expect(quits.hadHandBrakeExited.isEmpty)
        #expect(interruptionCoordinator.shouldConfirmAppQuit)

        runner.finishExiting()
        await ripTask.value
        await RipTestSupport.waitUntil { !quits.hadHandBrakeExited.isEmpty }

        #expect(quits.replies == [.terminateCancel, .terminateNow])
        #expect(quits.hadHandBrakeExited == [true])
        #expect(quits.wasFileLeft == [false])
    }

    @Test func windowCloseOrAppQuitCancelsRipAndDeletesIncompleteOutputFile() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.WaitingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        await viewModel.stopRipForWindowCloseOrAppQuit()

        #expect(testEnvironment.outputPaths.isEmpty)
        await ripTask.value

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(testEnvironment.outputPaths.isEmpty)
        #expect(logText.contains("Outcome: Canceled"))
        #expect(!viewModel.isEncoding)
    }
}
