//
//  RipEngineTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipEngineTests {

    @Test func emitsTypedProgressEventsFromHandBrakeOutput() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let engine = RipEngine(
            configuration: testEnvironment.configuration,
            fileManager: .default,
            handBrakeRunner: RipTestSupport.StubHandBrakeRunner(
                exitCode: 0,
                writesOutput: true
            )
        )
        let plan = await engine.makePlan(for: testEnvironment.dvd, outputURL: testEnvironment.outputURL)

        var progressValues: [Double] = []
        for await event in engine.events(for: plan, stopRequest: RipStopRequest()) {
            if case .progressUpdated(let progress) = event {
                progressValues.append(progress.value)
            }
        }

        #expect(progressValues == [1])
    }

    @Test func stopBeforeLaunchNeverStartsHandBrake() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.RecordingHandBrakeRunner()
        let engine = RipEngine(
            configuration: testEnvironment.configuration,
            fileManager: .default,
            handBrakeRunner: runner
        )
        let plan = await engine.makePlan(for: testEnvironment.dvd, outputURL: testEnvironment.outputURL)
        let stopRequest = RipStopRequest()
        stopRequest.request()

        var results: [RipResult] = []
        for await event in engine.events(for: plan, stopRequest: stopRequest) {
            if case .finished(let result) = event {
                results.append(result)
            }
        }

        #expect(runner.runCount == 0)
        #expect(results.count == 1)
        guard case .canceled(exitCode: nil, cleanup: .noMovie) = results.first else {
            Issue.record("Expected a canceled rip without an exit code, got \(results)")
            return
        }
    }

    /// The output folder can disappear after it's opened, as when its drive is unplugged.
    @Test func missingOutputFolderStopsTheRipBeforeHandBrakeRuns() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.RecordingHandBrakeRunner()
        let engine = RipEngine(
            configuration: testEnvironment.configuration,
            fileManager: .default,
            handBrakeRunner: runner
        )
        let plan = await engine.makePlan(
            for: testEnvironment.dvd,
            outputURL: testEnvironment.rootURL
                .appendingPathComponent("Missing", isDirectory: true)
                .appendingPathComponent("Movie.m4v")
        )

        var failureMessages: [String] = []
        for await event in engine.events(for: plan, stopRequest: RipStopRequest()) {
            if case .finished(.preflightFailed(let message)) = event {
                failureMessages.append(message)
            }
        }

        #expect(failureMessages == [AppStrings.outputDirectoryMissing])
        #expect(runner.runCount == 0)
    }

    /// The output folder can be slow to answer, and the window has to keep working.
    @Test func noFileWorkRunsOnTheMainThread() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let fileManager = RipTestSupport.MainThreadWatchingFileManager()
        let engine = RipEngine(
            configuration: testEnvironment.configuration,
            fileManager: fileManager,
            handBrakeRunner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: true)
        )
        let plan = await engine.makePlan(for: testEnvironment.dvd, outputURL: testEnvironment.outputURL)
        for await _ in engine.events(for: plan, stopRequest: RipStopRequest()) {}

        #expect(testEnvironment.outputPaths == ["Movie.m4v"])
        #expect(fileManager.callCount > 0)
        #expect(fileManager.mainThreadCallCount == 0)
    }
}
