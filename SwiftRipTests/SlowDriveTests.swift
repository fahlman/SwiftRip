//
//  SlowDriveTests.swift
//  SwiftRipTests
//

import Foundation
import Synchronization
import Testing
@testable import SwiftRip

/// Waiting for a slow drive holds one of the few threads that all Swift tasks share, which
/// are three on GitHub's Macs. Some of these tests hold one and need another, so several at
/// once could wait for good. They run one at a time, and only they can use the slow drives
/// below.
@MainActor
@Suite(.serialized)
struct SlowDriveTests {

    @Test func theDiscChosenLastIsUsed() async throws {
        let slowDVDURL = try RipTestSupport.makeDVDDirectory(named: "SLOW")
        let dvdURL = try RipTestSupport.makeDVDDirectory(named: "MOVIE")
        defer {
            try? FileManager.default.removeItem(at: slowDVDURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
        }

        let fileManager = SlowDriveFileManager(slowDrive: slowDVDURL)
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
        let slowDVDURL = try RipTestSupport.makeDVDDirectory(named: "SLOW")
        defer { try? FileManager.default.removeItem(at: slowDVDURL.deletingLastPathComponent()) }
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let fileManager = SlowDriveFileManager(slowDrive: slowDVDURL)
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
        let dvdURL = try RipTestSupport.makeDVDDirectory(named: "MOVIE")
        let slowDVDURL = try RipTestSupport.makeDVDDirectory(named: "SLOW")
        let otherDriveURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: dvdURL.deletingLastPathComponent())
            try? FileManager.default.removeItem(at: slowDVDURL.deletingLastPathComponent())
        }

        let fileManager = SlowDriveFileManager(slowDrive: slowDVDURL)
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

        let fileManager = SlowDriveFileManager(slowDrive: slowFolder)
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

        let fileManager = SlowDriveFileManager(slowDrive: testEnvironment.dvd.url)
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

    /// The drive comes back while SwiftRip is still looking for it.
    @Test func aLookThatEndsLateDoesNotUndoANewerOne() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let drive = try RipTestSupport.makeOutputDirectory(named: "Drive", in: testEnvironment.rootURL)
        let bookmarks = LateFailureBookmarks()
        let settings = AppSettings(
            userDefaults: try TestUserDefaults.make(),
            fileManager: .default,
            bookmarks: bookmarks,
            accessProvider: RipTestSupport.RecordingAccessProvider()
        )
        try settings.setOutputDirectory(drive)

        let firstLook = Task { await settings.findOutputDirectory() }
        for await _ in bookmarks.firstLook {}
        #expect(await settings.startAccessingOutputDirectory()?.url.path == drive.path)
        bookmarks.failFirstLook()
        await firstLook.value

        #expect(settings.outputDirectoryURL.path == drive.path)
    }
}

/// Takes until it's told to finish to say whether anything on one drive exists.
private nonisolated final class SlowDriveFileManager: FileManager, @unchecked Sendable {
    private let slowDrive: URL
    private let isWaiting = Mutex(false)
    private let gate = DispatchSemaphore(value: 0)

    var isWaitingForDrive: Bool { isWaiting.withLock { $0 } }

    init(slowDrive: URL) {
        self.slowDrive = slowDrive
    }

    func finishWaitingForDrive() {
        gate.signal()
    }

    /// It has answered before, but the next answer takes as long again.
    func fallAsleep() {
        gate.wait()
        isWaiting.withLock { $0 = false }
    }

    override func fileExists(atPath path: String, isDirectory: UnsafeMutablePointer<ObjCBool>?) -> Bool {
        if path == slowDrive.path || path.hasPrefix(slowDrive.path + "/") {
            isWaiting.withLock { $0 = true }
            gate.wait()
            // Once the drive has answered, it's awake.
            gate.signal()
        }
        return super.fileExists(atPath: path, isDirectory: isDirectory)
    }
}

/// Bookmarks whose first look fails, as for a drive that's away, but only once
/// `failFirstLook()` says so. Later looks find the folder at once.
private nonisolated final class LateFailureBookmarks: DirectoryBookmarking {
    let firstLook: AsyncStream<Void>
    private let firstLookStarted: AsyncStream<Void>.Continuation
    private let firstLookMayFail = DispatchSemaphore(value: 0)
    private let lookCount = Mutex(0)

    init() {
        (firstLook, firstLookStarted) = AsyncStream.makeStream()
    }

    func failFirstLook() {
        firstLookMayFail.signal()
    }

    func bookmarkData(for url: URL) throws -> Data {
        try RipTestSupport.PathBookmarks().bookmarkData(for: url)
    }

    func resolve(_ bookmarkData: Data) throws -> (url: URL, isStale: Bool) {
        let look = lookCount.withLock {
            $0 += 1
            return $0
        }
        guard look == 1 else { return try RipTestSupport.PathBookmarks().resolve(bookmarkData) }

        firstLookStarted.finish()
        if Thread.isMainThread {
            // Waiting here would keep the test from ever going on.
            Issue.record("Looking for the folder holds up the main thread.")
        } else {
            firstLookMayFail.wait()
        }
        throw CocoaError(.fileNoSuchFile)
    }
}
