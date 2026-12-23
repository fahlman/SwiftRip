//
//  RipViewModelSuccessTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipViewModelSuccessTests {

    /// HandBrake skips what it can't read and exits with code 0 either way.
    @Test(arguments: [false, true])
    func aMovieWithMissingPartsIsReportedAndKeepsTheDisc(_ hasReadError: Bool) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        testEnvironment.appSettings.shouldAutoEjectAfterSuccessfulRip = true

        let runner = RipTestSupport.ScriptedHandBrakeRunner()
        runner.print("[11:35:06] Starting work at: Sat May 23 11:35:06 2026\n", to: .standardError)
        runner.print("[11:35:06]   + /Volumes/ERROR: dvdnav: Read Error/Movie\n", to: .standardError)
        runner.print("Encoding: task 1 of 1, 50.00 %\n")
        if hasReadError {
            runner.print("ERROR: dvdnav: Read Error, Error reading NAV packet.\n", to: .standardError)
        }
        runner.exit(code: 0)

        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let dvdDeviceEjector = RipTestSupport.RecordingDVDDeviceEjector()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            ripNotifier: ripNotifier,
            dvdDeviceEjector: dvdDeviceEjector
        )
        let result = await viewModel.startRip { _ in }

        #expect(ripNotifier.completedOutputURLs == [testEnvironment.outputURL])
        #expect(ripNotifier.missingPartsValues == [hasReadError])
        #expect(testEnvironment.outputPaths == ["Movie.m4v"])
        // Ejecting the disc clears the window's link to the log.
        let logURL = try #require(FileManager.default.contentsOfDirectory(
            at: testEnvironment.logDirectory,
            includingPropertiesForKeys: nil
        ).first)
        let logText = try String(contentsOf: logURL, encoding: .utf8)
        let missingParts = AppStrings.missingParts(fileName: "Movie.m4v")
        #expect(logText.contains(missingParts) == hasReadError)
        #expect(logText.contains(AppStrings.ripLogRipCompletedSuccessfully()) == !hasReadError)
        #expect(logText.contains("Outcome: Completed") == !hasReadError)

        if hasReadError {
            let logStatus = AppStrings.logSaved(to: try #require(viewModel.logFileURL).path)
            #expect(result == .endedWithMissingParts(message: "\(missingParts) \(logStatus)"))
            #expect(viewModel.movieHasMissingParts)
            #expect(dvdDeviceEjector.ejectedURLs.isEmpty)
            #expect(viewModel.commandAvailability.canEject)
        } else {
            #expect(result == .ended)
            #expect(dvdDeviceEjector.ejectedURLs == [testEnvironment.dvd.url])
        }
    }

    @Test func successfulRipKeepsOutputFileAndRevealsIt() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 0,
            writesOutput: true
        )
        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            ripNotifier: ripNotifier
        )
        let outputURL = testEnvironment.outputURL
        var revealedURL: URL?

        await viewModel.startRip { url in
            revealedURL = url
        }
        await RipTestSupport.waitUntil { revealedURL != nil }

        let logURL = try #require(viewModel.logFileURL)
        let logText = try String(contentsOf: logURL, encoding: .utf8)

        #expect(FileManager.default.fileExists(atPath: outputURL.path))
        #expect(revealedURL == outputURL)
        #expect(ripNotifier.completedOutputURLs == [outputURL])
        #expect(viewModel.commandAvailability.canEject)
        #expect(logText.contains("Outcome: Completed"))
        #expect(logText.contains("SwiftRip: Selected DVD: Movie"))
        #expect(logText.contains("SwiftRip: Output file: \(outputURL.path)"))
        #expect(logText.contains("SwiftRip: Started ripping Movie"))
        #expect(logText.contains("SwiftRip: Rip completed successfully"))
        #expect(logText.contains("Completed output protected from cancellation cleanup"))
        #expect(!viewModel.isEncoding)
    }

    @Test func successfulRipStopsDVDInputAccess() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let inputAccessProvider = RipTestSupport.RecordingAccessProvider()
        let viewModel = RipTestSupport.makeViewModel(
            configuration: testEnvironment.configuration,
            handBrakeRunner: RipTestSupport.StubHandBrakeRunner(
                exitCode: 0,
                writesOutput: true
            ),
            dvdInputAccessProvider: inputAccessProvider,
            appSettings: testEnvironment.appSettings,
            logDirectoryURL: testEnvironment.logDirectory
        )

        #expect(await viewModel.chooseDVD(at: testEnvironment.dvd.url) == .selected)
        await viewModel.startRip { _ in }

        #expect(inputAccessProvider.accesses.first?.stopCount == 1)
        #expect(viewModel.movieURL == testEnvironment.outputURL)
    }

    /// Ejecting it would take out the whole drive it's on.
    @Test func aDVDFolderIsNeverEjected() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        testEnvironment.appSettings.shouldAutoEjectAfterSuccessfulRip = true

        let dvdDeviceEjector = RipTestSupport.RecordingDVDDeviceEjector()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: true),
            dvdDeviceEjector: dvdDeviceEjector
        )
        #expect(await viewModel.chooseDVD(at: testEnvironment.dvd.url) == .selected)

        #expect(await viewModel.startRip { _ in } == .ended)
        await viewModel.ejectCompletedDVD()

        #expect(dvdDeviceEjector.ejectedURLs.isEmpty)
        #expect(viewModel.hasSelectedDVD)
        #expect(!viewModel.commandAvailability.canEject)
        // It's done, as a disc would be.
        #expect(!viewModel.commandAvailability.canRip)
        #expect(viewModel.commandAvailability.canChooseDVD)
    }

    @Test func outputCreatedAfterSelectionIsNotOverwritten() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ArgumentOutputCreatingHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        try "existing output".write(to: testEnvironment.outputURL, atomically: true, encoding: .utf8)

        await viewModel.startRip { _ in }

        let expectedOutputURL = testEnvironment.rootURL.appendingPathComponent("Movie 2.m4v")
        let originalOutputText = try String(contentsOf: testEnvironment.outputURL, encoding: .utf8)

        #expect(originalOutputText == "existing output")
        #expect(try String(contentsOf: expectedOutputURL, encoding: .utf8) == "complete output")

        #expect(viewModel.movieURL == expectedOutputURL)

        // HandBrake writes in a folder of its own, which is gone afterwards.
        let workingFolderURL = try #require(runner.outputURLs.first).deletingLastPathComponent()
        #expect(workingFolderURL.deletingLastPathComponent().path == testEnvironment.rootURL.path)
        #expect(testEnvironment.outputPaths == ["Movie 2.m4v", "Movie.m4v"])
        #expect(viewModel.commandAvailability.canEject)
    }

    @Test func successfulRipUsesCompletionPreferencesAndCanSkipReveal() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = testEnvironment.appSettings
        appSettings.completionSound = .none
        appSettings.isCompletionNotificationEnabled = false
        appSettings.shouldRevealCompletedFile = false
        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 0,
            writesOutput: true
        )
        let ripNotifier = RipTestSupport.RecordingRipNotifier()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            ripNotifier: ripNotifier
        )
        var revealedURL: URL?

        await viewModel.startRip { url in
            revealedURL = url
        }

        #expect(revealedURL == nil)
        #expect(ripNotifier.completedOutputURLs == [testEnvironment.outputURL])
        #expect(ripNotifier.completionSounds == [.none])
        #expect(ripNotifier.notificationEnabledValues == [false])
        #expect(viewModel.commandAvailability.canEject)
    }

    @Test func successfulRipCanAutoEjectDVD() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = testEnvironment.appSettings
        appSettings.shouldAutoEjectAfterSuccessfulRip = true
        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 0,
            writesOutput: true
        )
        let dvdDeviceEjector = RipTestSupport.RecordingDVDDeviceEjector()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            dvdDeviceEjector: dvdDeviceEjector
        )

        await viewModel.startRip { _ in }

        #expect(FileManager.default.fileExists(atPath: testEnvironment.outputURL.path))
        #expect(dvdDeviceEjector.ejectedURLs == [URL(fileURLWithPath: testEnvironment.dvd.path, isDirectory: true)])
        #expect(!viewModel.hasSelectedDVD)
    }

    @Test func successfulRipWithAutoEjectFailureKeepsOutputAndCompletedState() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let appSettings = testEnvironment.appSettings
        appSettings.shouldAutoEjectAfterSuccessfulRip = true
        let runner = RipTestSupport.StubHandBrakeRunner(
            exitCode: 0,
            writesOutput: true
        )
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            dvdDeviceEjector: RipTestSupport.ThrowingDVDDeviceEjector(
                error: CocoaError(.fileManagerUnmountUnknown, userInfo: [NSLocalizedDescriptionKey: "Could not eject disc"])
            )
        )

        #expect(await viewModel.startRip { _ in } == .notEjected(message: "Could not eject disc"))

        #expect(FileManager.default.fileExists(atPath: testEnvironment.outputURL.path))
        #expect(viewModel.commandAvailability.canEject)
        #expect(viewModel.ejectFailureMessage == "Could not eject disc")
    }

    /// macOS says only that the disk couldn't be ejected, so SwiftRip has to say why.
    @Test func aDiscInUseIsNamedAsTheReason() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let busy = CocoaError(.fileManagerUnmountBusy, userInfo: [NSLocalizedDescriptionKey: "Could not eject disc"])
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: true),
            dvdDeviceEjector: RipTestSupport.ThrowingDVDDeviceEjector(error: busy)
        )
        await viewModel.startRip { _ in }
        await viewModel.ejectCompletedDVD()

        #expect(viewModel.ejectFailureMessage == AppStrings.ejectFailedDVDInUse)
    }

    /// The window keeps working while a drive ejects, but nothing may use the disc.
    @Test func nothingElseUsesADiscThatIsBeingEjected() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let ejector = RipTestSupport.SlowDVDDeviceEjector()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: true),
            dvdDeviceEjector: ejector
        )
        await viewModel.startRip { _ in }
        let ejectTask = Task { await viewModel.ejectCompletedDVD() }
        await RipTestSupport.waitUntil { ejector.ejectCount == 1 }

        #expect(!viewModel.commandAvailability.canChooseDVD)
        #expect(!viewModel.commandAvailability.canRip)
        #expect(!viewModel.commandAvailability.canEject)
        #expect(await viewModel.chooseDVD(at: testEnvironment.dvd.url) == .ignored)
        #expect(await viewModel.startRip { _ in } == .ignored)
        await viewModel.ejectCompletedDVD()
        #expect(ejector.ejectCount == 1)
        #expect(viewModel.selectedDVD == testEnvironment.dvd)

        // It fails, so the disc is still in and can be ejected again.
        ejector.finishEjecting()
        await ejectTask.value
        #expect(viewModel.commandAvailability.canEject)
        #expect(viewModel.ejectFailureMessage != nil)
        await viewModel.ejectCompletedDVD()
        #expect(ejector.ejectCount == 2)
        #expect(!viewModel.hasSelectedDVD)
        #expect(viewModel.commandAvailability.canChooseDVD)
    }
}
