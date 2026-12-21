//
//  ProcessHandBrakeRunnerTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct ProcessHandBrakeRunnerTests {

    @Test func forwardsStandardOutputAndStandardError() async {
        let runner = ProcessHandBrakeRunner()

        let (exitCode, outputs) = await collect(
            runner,
            executablePath: "/bin/sh",
            arguments: ["-c", "echo standard-output; echo standard-error >&2"]
        )

        #expect(exitCode == 0)
        #expect(outputs.contains { $0.channel == .standardOutput && $0.text.contains("standard-output") })
        #expect(outputs.contains { $0.channel == .standardError && $0.text.contains("standard-error") })
    }

    @Test func forwardsOutputWithoutTrailingNewline() async {
        let runner = ProcessHandBrakeRunner()

        let (exitCode, outputs) = await collect(
            runner,
            executablePath: "/bin/sh",
            arguments: ["-c", "printf partial-output"]
        )

        #expect(exitCode == 0)
        #expect(outputs.map(\.text).joined().contains("partial-output"))
    }

    @Test func launchFailureReturnsFailureAndReportsOutput() async {
        let runner = ProcessHandBrakeRunner()

        let (exitCode, outputs) = await collect(
            runner,
            executablePath: "/missing/HandBrakeCLI",
            arguments: []
        )

        #expect(exitCode == -1)
        #expect(outputs.contains { $0.channel == .standardError && $0.text.contains("Failed to launch HandBrakeCLI") })
    }

    @Test func stopEndsARunningProcessAndReportsItsExit() async {
        let runner = ProcessHandBrakeRunner()
        let stopRequest = RipStopRequest()
        var exitCode: Int32?

        for await event in runner.events(
            executablePath: "/bin/sh",
            arguments: ["-c", "trap 'exit 42' TERM; echo ready; while true; do sleep 0.1; done"],
            stopRequest: stopRequest
        ) {
            switch event {
            case .output:
                stopRequest.request()
            case .terminated(let code):
                exitCode = code
            }
        }

        #expect(exitCode == 42)
    }

    @Test func stopBeforeLaunchRunsNothing() async {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let stopRequest = RipStopRequest()
        stopRequest.request()

        let (exitCode, outputs) = await collect(
            ProcessHandBrakeRunner(),
            executablePath: "/usr/bin/touch",
            arguments: [fileURL.path],
            stopRequest: stopRequest
        )

        #expect(exitCode == nil)
        #expect(outputs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    private func collect(
        _ runner: ProcessHandBrakeRunner,
        executablePath: String,
        arguments: [String],
        stopRequest: RipStopRequest = RipStopRequest()
    ) async -> (Int32?, [HandBrakeOutput]) {
        var exitCode: Int32?
        var outputs: [HandBrakeOutput] = []

        for await event in runner.events(
            executablePath: executablePath,
            arguments: arguments,
            stopRequest: stopRequest
        ) {
            switch event {
            case .output(let output):
                outputs.append(output)
            case .terminated(let code):
                exitCode = code
            }
        }

        return (exitCode, outputs)
    }
}
