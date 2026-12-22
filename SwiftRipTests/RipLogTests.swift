//
//  RipLogTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipLogTests {

    @Test func recordsAWholeRip() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let startedAt = Date(timeIntervalSince1970: 1_767_323_045)
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: RipTestSupport.StubHandBrakeRunner(exitCode: 0, writesOutput: true),
            dateProvider: { startedAt }
        )
        await viewModel.startRip { _ in }

        let logURL = try #require(viewModel.logFileURL)
        #expect(logURL.deletingLastPathComponent().path == testEnvironment.logDirectory.path)
        #expect(logURL.lastPathComponent == "Movie-\(FileNameDate.second(startedAt)).log")

        // The app's version and the working folder's name differ from run to run.
        let configuration = testEnvironment.configuration
        let outputPath = testEnvironment.outputURL.path
        var lines = try String(contentsOf: logURL, encoding: .utf8).components(separatedBy: "\n")
        try #require(lines.count > 9)
        #expect(lines.remove(at: 9).hasPrefix("Command: \(configuration.handBrakeCLIPath) --preset-import-file "))
        #expect(lines.remove(at: 1).hasPrefix("App: SwiftRip "))
        #expect(lines == [
            "SwiftRip Log",
            "Started: 2026-01-02T03:04:05.000Z",
            "DVD: Movie",
            "Input: \(testEnvironment.dvd.path)",
            "Output: \(outputPath)",
            "HandBrakeCLI: \(configuration.handBrakeCLIPath)",
            "libdvdcss: \(configuration.libdvdcssPath)",
            "Preset: \(configuration.presetURL.path)",
            "",
            "SwiftRip: Selected DVD: Movie",
            "SwiftRip: Output file: \(outputPath)",
            "",
            "SwiftRip: Started ripping Movie",
            "Encoding: task 1 of 1, 100.00 %",
            "",
            "SwiftRip: Rip completed successfully",
            "SwiftRip: Completed output protected from cancellation cleanup: \(outputPath)",
            "Outcome: Completed",
            "Finished: 2026-01-02T03:04:05.000Z",
            "Elapsed: 0.00 seconds",
            "",
            "Exit code: 0",
            ""
        ])
    }

    /// Writing can fail partway through, such as on a full disk, and then work.
    @Test func keepsReportingItsFirstFailure() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }
        let log = await RipLog(
            plan: RipPlan(
                request: RipRequest(input: testEnvironment.dvd, outputURL: testEnvironment.outputURL),
                movieURL: testEnvironment.outputURL,
                arguments: []
            ),
            configuration: testEnvironment.configuration,
            directoryURL: testEnvironment.logDirectory,
            now: Date.init
        )
        await log.append("one")
        #expect(await log.status == AppStrings.logSaved(to: log.url.path))

        try FileManager.default.removeItem(at: log.url)
        await log.append("two")
        let failure = await log.status
        #expect(failure.hasPrefix(AppStrings.couldNotWriteLog("")))

        try "".write(to: log.url, atomically: true, encoding: .utf8)
        await log.append("three")
        #expect(await log.status == failure)
        #expect(try String(contentsOf: log.url, encoding: .utf8) == "three")
    }
}
