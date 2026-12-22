//
//  RipTestEnvironmentSupport.swift
//  SwiftRipTests
//

import Foundation
import Synchronization
import Testing
@testable import SwiftRip

extension RipTestSupport {
    /// Returns once `condition` is true. A busy Mac can take seconds to get there, so
    /// this gives up only after a minute, and then fails the test instead of letting
    /// it carry on.
    @MainActor
    static func waitUntil(
        sourceLocation: SourceLocation = #_sourceLocation,
        _ condition: @escaping @MainActor () -> Bool
    ) async {
        let deadline = ContinuousClock.now + .seconds(60)
        while !condition() {
            guard ContinuousClock.now < deadline else {
                Issue.record("Waited a minute for a state change that never came.", sourceLocation: sourceLocation)
                return
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor
    static func makeViewModel(
        configuration: RipConfiguration = .production,
        fileManager: FileManager = .default,
        handBrakeRunner: HandBrakeRunning = StubHandBrakeRunner(exitCode: 0, writesOutput: false),
        dvdInputAccessProvider: any SecurityScopedResourceAccessProviding = RecordingAccessProvider(),
        appSettings: AppSettings,
        ripNotifier: RipNotifying = NoOpRipNotifier(),
        dvdDeviceEjector: DVDDeviceEjecting = NoOpDVDDeviceEjector(),
        logDirectoryURL: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true),
        dateProvider: @escaping @Sendable () -> Date = Date.init
    ) -> RipViewModel {
        RipViewModel(environment: RipEnvironment(
            configuration: configuration,
            fileManager: fileManager,
            handBrakeRunner: handBrakeRunner,
            dvdInputAccessProvider: dvdInputAccessProvider,
            appSettings: appSettings,
            ripNotifier: ripNotifier,
            dvdDeviceEjector: dvdDeviceEjector,
            logDirectoryURL: logDirectoryURL,
            dateProvider: dateProvider
        ))
    }

    @MainActor
    static func makeRunnableViewModel(
        environment: RunnableTestEnvironment,
        runner: HandBrakeRunning,
        fileManager: FileManager = .default,
        ripNotifier: RipNotifying = NoOpRipNotifier(),
        dvdDeviceEjector: DVDDeviceEjecting = NoOpDVDDeviceEjector(),
        dateProvider: @escaping @Sendable () -> Date = Date.init
    ) -> RipViewModel {
        let viewModel = makeViewModel(
            configuration: environment.configuration,
            fileManager: fileManager,
            handBrakeRunner: runner,
            appSettings: environment.appSettings,
            ripNotifier: ripNotifier,
            dvdDeviceEjector: dvdDeviceEjector,
            logDirectoryURL: environment.logDirectory,
            dateProvider: dateProvider
        )
        viewModel.selectDVD(environment.dvd)
        return viewModel
    }

    @MainActor
    static func makeRunnableTestEnvironment() throws -> RunnableTestEnvironment {
        let rootURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        let toolDirectory = rootURL.appendingPathComponent("Tools", isDirectory: true)
        let dvdURL = rootURL.appendingPathComponent("Movie", isDirectory: true)
        let videoTSURL = dvdURL.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        let outputURL = rootURL.appendingPathComponent("Movie.m4v")
        let logDirectory = rootURL.appendingPathComponent("Logs", isDirectory: true)
        let handBrakeURL = toolDirectory.appendingPathComponent(RipConfiguration.handBrakeCLIExecutableName)
        let libdvdcssURL = toolDirectory.appendingPathComponent(RipConfiguration.libdvdcssLibraryName)
        let presetURL = toolDirectory.appendingPathComponent(
            "\(RipConfiguration.presetResourceName).\(RipConfiguration.presetFileExtension)"
        )

        try FileManager.default.createDirectory(at: toolDirectory, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: videoTSURL, withIntermediateDirectories: true)
        try "tool".write(to: handBrakeURL, atomically: true, encoding: .utf8)
        try "library".write(to: libdvdcssURL, atomically: true, encoding: .utf8)
        try "{}".write(to: presetURL, atomically: true, encoding: .utf8)

        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: handBrakeURL.path
        )

        let appSettings = try makeTestAppSettings()
        try appSettings.setOutputDirectory(rootURL)

        return RunnableTestEnvironment(
            rootURL: rootURL,
            configuration: RipConfiguration(
                handBrakeCLIPath: handBrakeURL.path,
                libdvdcssPath: libdvdcssURL.path,
                presetURL: presetURL
            ),
            dvd: DVDVolume(id: dvdURL.path, name: dvdURL.lastPathComponent, path: dvdURL.path),
            appSettings: appSettings,
            outputURL: outputURL,
            logDirectory: logDirectory
        )
    }

    /// Can't read a file's attributes the first time it's asked.
    final class UnreadableOnceFileManager: FileManager, @unchecked Sendable {
        private var hasFailed = false

        override func attributesOfItem(atPath path: String) throws -> [FileAttributeKey: Any] {
            guard hasFailed else {
                hasFailed = true
                throw CocoaError(.fileReadUnknown)
            }
            return try super.attributesOfItem(atPath: path)
        }
    }

    /// Takes until it's told to finish to say whether anything on one drive exists.
    nonisolated final class SlowDriveFileManager: FileManager, @unchecked Sendable {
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

        override func fileExists(atPath path: String, isDirectory: UnsafeMutablePointer<ObjCBool>?) -> Bool {
            if path.hasPrefix(slowDrive.path) {
                isWaiting.withLock { $0 = true }
                gate.wait()
            }
            return super.fileExists(atPath: path, isDirectory: isDirectory)
        }
    }

    /// Says how much space is free on every drive.
    final class FreeSpaceFileManager: FileManager, @unchecked Sendable {
        private let freeSpace: Int64

        init(_ freeSpace: Int64) {
            self.freeSpace = freeSpace
        }

        override func attributesOfFileSystem(forPath path: String) throws -> [FileAttributeKey: Any] {
            [.systemFreeSize: NSNumber(value: freeSpace)]
        }
    }

    /// Counts the calls a rip makes, and those that hold up the main thread.
    nonisolated final class MainThreadWatchingFileManager: FileManager, @unchecked Sendable {
        private let counts = Mutex((all: 0, onMainThread: 0))

        var callCount: Int { counts.withLock { $0.all } }
        var mainThreadCallCount: Int { counts.withLock { $0.onMainThread } }

        private func recordCall() {
            counts.withLock {
                $0.all += 1
                $0.onMainThread += Thread.isMainThread ? 1 : 0
            }
        }

        override func fileExists(atPath path: String) -> Bool {
            recordCall()
            return super.fileExists(atPath: path)
        }

        override func fileExists(atPath path: String, isDirectory: UnsafeMutablePointer<ObjCBool>?) -> Bool {
            recordCall()
            return super.fileExists(atPath: path, isDirectory: isDirectory)
        }

        override func createDirectory(
            at url: URL,
            withIntermediateDirectories createIntermediates: Bool,
            attributes: [FileAttributeKey: Any]? = nil
        ) throws {
            recordCall()
            try super.createDirectory(at: url, withIntermediateDirectories: createIntermediates, attributes: attributes)
        }

        override func attributesOfItem(atPath path: String) throws -> [FileAttributeKey: Any] {
            recordCall()
            return try super.attributesOfItem(atPath: path)
        }
    }

    struct RunnableTestEnvironment {
        let rootURL: URL
        let configuration: RipConfiguration
        let dvd: DVDVolume
        /// Rips are saved in `rootURL`.
        let appSettings: AppSettings
        /// Where a rip of `dvd` is saved.
        let outputURL: URL
        let logDirectory: URL

        /// Every movie and working folder in the output folder.
        var outputPaths: [String] {
            let paths = FileManager.default.subpaths(atPath: rootURL.path) ?? []
            return paths.filter { $0.hasSuffix(".m4v") || $0.hasPrefix("SwiftRip-") }.sorted()
        }

        func cleanup() {
            try? FileManager.default.removeItem(at: rootURL)
        }
    }
}
