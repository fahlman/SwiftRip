//
//  ProcessHandBrakeRunnerTests.swift
//  SwiftRipTests
//

import Darwin
import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct ProcessHandBrakeRunnerTests {

    @Test func forwardsStandardOutputAndStandardError() async {
        let runner = ProcessHandBrakeRunner()

        let (outcome, outputs) = await collect(
            runner,
            executablePath: "/bin/sh",
            arguments: ["-c", "echo standard-output; echo standard-error >&2"]
        )

        #expect(outcome == .exited(code: 0))
        #expect(outputs.contains { $0.channel == .standardOutput && $0.text.contains("standard-output") })
        #expect(outputs.contains { $0.channel == .standardError && $0.text.contains("standard-error") })
    }

    @Test func forwardsOutputWithoutTrailingNewline() async {
        let runner = ProcessHandBrakeRunner()

        let (outcome, outputs) = await collect(
            runner,
            executablePath: "/bin/sh",
            arguments: ["-c", "printf partial-output"]
        )

        #expect(outcome == .exited(code: 0))
        #expect(outputs.map(\.text).joined().contains("partial-output"))
    }

    @Test func launchFailureReturnsFailureAndReportsOutput() async {
        let runner = ProcessHandBrakeRunner()

        let (outcome, outputs) = await collect(
            runner,
            executablePath: "/missing/HandBrakeCLI",
            arguments: []
        )

        #expect(outcome == .launchFailed)
        #expect(outputs.contains { $0.channel == .standardError && $0.text.contains("Failed to launch HandBrakeCLI") })
    }

    @Test func stopEndsARunningProcessAndReportsItsExit() async {
        let runner = ProcessHandBrakeRunner()
        let stopRequest = RipStopRequest()
        var outcome: HandBrakeOutcome?

        for await event in runner.events(
            executablePath: "/bin/sh",
            arguments: ["-c", "echo ready; exec sleep 60"],
            stopRequest: stopRequest
        ) {
            switch event {
            case .output:
                stopRequest.request()
            case .ended(let handBrakeOutcome):
                outcome = handBrakeOutcome
            }
        }

        #expect(outcome == .stopped(exitCode: SIGTERM))
    }

    /// A signal's number could pass for an exit code: 5 is a crash, but also how
    /// HandBrake says it can't read the disc. This signal leaves no crash report.
    @Test func aSignalIsNotTakenForAnExitCode() async {
        let (outcome, _) = await collect(
            ProcessHandBrakeRunner(),
            executablePath: "/bin/sh",
            arguments: ["-c", "kill -KILL $$"]
        )

        #expect(outcome == .exited(code: 128 + SIGKILL))
    }

    /// More processes than the Mac has cores, all silent after their first line.
    /// None may hold up reading from the others.
    @Test func silentProcessesDoNotDelayEachOthersOutput() async {
        let stopRequests = (0...ProcessInfo.processInfo.activeProcessorCount).map { _ in RipStopRequest() }
        let (firstLines, reportFirstLine) = AsyncStream<Void>.makeStream()

        let runs = stopRequests.map { stopRequest in
            Task {
                var outcome: HandBrakeOutcome?
                for await event in ProcessHandBrakeRunner().events(
                    executablePath: "/bin/sh",
                    arguments: ["-c", "echo ready; exec sleep 60"],
                    stopRequest: stopRequest
                ) {
                    switch event {
                    case .output:
                        reportFirstLine.yield()
                    case .ended(let handBrakeOutcome):
                        outcome = handBrakeOutcome
                    }
                }
                return outcome
            }
        }

        for await _ in firstLines.prefix(stopRequests.count) {}
        stopRequests.forEach { $0.request() }

        for run in runs {
            #expect(await run.value == .stopped(exitCode: SIGTERM))
        }
    }

    /// The last output can take longer to read than the process takes to exit.
    /// Here a child process it leaves behind keeps its output open.
    @Test(arguments: [0, 3] as [Int32])
    func stopAfterTheProcessExitedKeepsItsOutcome(_ code: Int32) async throws {
        let directoryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directoryURL) }
        let closeOutput = "while [ -d \"$1\" ] && [ ! -e \"$1/close\" ]; do sleep 0.05; done"
        let stopRequest = RipStopRequest()
        var outcome: HandBrakeOutcome?

        for await event in ProcessHandBrakeRunner().events(
            executablePath: "/bin/sh",
            arguments: ["-c", "(\(closeOutput)) & echo $$; exit $2", "sh", directoryURL.path, String(code)],
            stopRequest: stopRequest
        ) {
            switch event {
            case .output(let output):
                let processID = try #require(pid_t(output.text.trimmingCharacters(in: .whitespacesAndNewlines)))
                await RipTestSupport.waitUntil { kill(processID, 0) == -1 && errno == ESRCH }
                #expect(kill(processID, 0) == -1)

                stopRequest.request()
                try Data().write(to: directoryURL.appendingPathComponent("close"))
            case .ended(let handBrakeOutcome):
                outcome = handBrakeOutcome
            }
        }

        #expect(outcome == .exited(code: code))
    }

    @Test func stopBeforeLaunchRunsNothing() async {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let stopRequest = RipStopRequest()
        stopRequest.request()

        let (outcome, outputs) = await collect(
            ProcessHandBrakeRunner(),
            executablePath: "/usr/bin/touch",
            arguments: [fileURL.path],
            stopRequest: stopRequest
        )

        #expect(outcome == .stoppedBeforeLaunch)
        #expect(outputs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    /// The user's own choice to stop is what the rip should end with.
    @Test(arguments: [false, true])
    func aDiscGoneBeforeLaunchRunsNothing(isStopRequested: Bool) async {
        let fileURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fileURL) }
        let stopRequest = RipStopRequest()
        stopRequest.discDidGoAway()
        if isStopRequested {
            stopRequest.request()
        }

        let (outcome, outputs) = await collect(
            ProcessHandBrakeRunner(),
            executablePath: "/usr/bin/touch",
            arguments: [fileURL.path],
            stopRequest: stopRequest
        )

        #expect(outcome == (isStopRequested ? .stoppedBeforeLaunch : .discGoneBeforeLaunch))
        #expect(outputs.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    private func collect(
        _ runner: ProcessHandBrakeRunner,
        executablePath: String,
        arguments: [String],
        stopRequest: RipStopRequest = RipStopRequest()
    ) async -> (HandBrakeOutcome?, [HandBrakeOutput]) {
        var outcome: HandBrakeOutcome?
        var outputs: [HandBrakeOutput] = []

        for await event in runner.events(
            executablePath: executablePath,
            arguments: arguments,
            stopRequest: stopRequest
        ) {
            switch event {
            case .output(let output):
                outputs.append(output)
            case .ended(let handBrakeOutcome):
                outcome = handBrakeOutcome
            }
        }

        return (outcome, outputs)
    }
}
