//
//  HandBrakeRunnerFakes.swift
//  SwiftRipTests
//

import Foundation
@testable import SwiftRip

extension RipStopRequest {
    func waitForRequest() async {
        await withCheckedContinuation { continuation in
            onRequest { continuation.resume() }
        }
    }
}

extension RipTestSupport {
    static func outputURL(from arguments: [String]) -> URL? {
        guard let outputFlagIndex = arguments.firstIndex(of: "-o") else { return nil }
        let outputPathIndex = arguments.index(after: outputFlagIndex)
        guard arguments.indices.contains(outputPathIndex) else { return nil }

        return URL(fileURLWithPath: arguments[outputPathIndex])
    }

    struct StubHandBrakeRunner: HandBrakeRunning {
        let exitCode: Int32
        let writesOutput: Bool

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                continuation.yield(.output(HandBrakeOutput(channel: .standardOutput, text: "Encoding: task 1 of 1, 100.00 %\n")))

                if writesOutput, let outputURL = RipTestSupport.outputURL(from: arguments) {
                    try? "partial-or-complete output".write(to: outputURL, atomically: true, encoding: .utf8)
                }

                continuation.yield(.ended(.exited(code: exitCode)))
                continuation.finish()
            }
        }
    }

    @MainActor
    final class WaitingHandBrakeRunner: HandBrakeRunning {
        private(set) var runCount = 0

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    runCount += 1
                    continuation.yield(.output(HandBrakeOutput(channel: .standardOutput, text: "Encoding: task 1 of 1, 1.00 %\n")))
                    if let outputURL = RipTestSupport.outputURL(from: arguments) {
                        try? "incomplete output".write(to: outputURL, atomically: true, encoding: .utf8)
                    }

                    await stopRequest.waitForRequest()

                    continuation.yield(.output(HandBrakeOutput(channel: .standardError, text: "Canceled.\n")))
                    continuation.yield(.ended(.stopped(exitCode: 15)))
                    continuation.finish()
                }
            }
        }
    }

    /// Prints what a test tells it to, and exits when it's told to.
    final class ScriptedHandBrakeRunner: HandBrakeRunning {
        private let script = AsyncStream<HandBrakeEvent>.makeStream()
        private let movie: String

        init(movie: String = "movie") {
            self.movie = movie
        }

        func print(_ text: String, to channel: HandBrakeOutputChannel = .standardOutput) {
            script.continuation.yield(.output(HandBrakeOutput(channel: channel, text: text)))
        }

        func exit(code: Int32) {
            script.continuation.yield(.ended(.exited(code: code)))
            script.continuation.finish()
        }

        func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            if let outputURL = RipTestSupport.outputURL(from: arguments) {
                try? movie.write(to: outputURL, atomically: true, encoding: .utf8)
            }
            return script.stream
        }
    }

    /// Hands over to the real runner once a test lets it, with a shell in HandBrake's
    /// place that writes a movie.
    @MainActor
    final class HeldHandBrakeRunner: HandBrakeRunning {
        private(set) var isHolding = false
        private let gate = AsyncStream<Void>.makeStream()

        func letGo() {
            gate.continuation.finish()
        }

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    isHolding = true
                    for await _ in gate.stream {}

                    let moviePath = RipTestSupport.outputURL(from: arguments)?.path ?? ""
                    for await event in ProcessHandBrakeRunner().events(
                        executablePath: "/bin/sh",
                        arguments: ["-c", "echo launched; echo movie > \"$1\"", "sh", moviePath],
                        stopRequest: stopRequest
                    ) {
                        continuation.yield(event)
                    }
                    continuation.finish()
                }
            }
        }
    }

    @MainActor
    final class RecordingHandBrakeRunner: HandBrakeRunning {
        private(set) var runCount = 0

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    runCount += 1
                    continuation.yield(.ended(.exited(code: 0)))
                    continuation.finish()
                }
            }
        }
    }

    /// Prints what a test gives it, when the test gives it.
    @MainActor
    final class PromptedHandBrakeRunner: HandBrakeRunning {
        private let output = AsyncStream<String>.makeStream()

        func say(_ text: String) {
            output.continuation.yield(text)
        }

        func exit() {
            output.continuation.finish()
        }

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    for await text in output.stream {
                        continuation.yield(.output(HandBrakeOutput(channel: .standardOutput, text: text)))
                    }
                    continuation.yield(.ended(.exited(code: 0)))
                    continuation.finish()
                }
            }
        }
    }

    /// Stands in for a HandBrake that is slow to end. Asked to stop, it waits for
    /// `finishExiting()`, and only then writes its output file and exits. Without
    /// `writesOutput`, it was still scanning the disc and never wrote one.
    @MainActor
    final class SlowToExitHandBrakeRunner: HandBrakeRunning {
        private(set) var runCount = 0
        private(set) var isStopping = false
        private(set) var hasExited = false
        /// Called as HandBrake launches, before it prints anything.
        var onLaunch: @MainActor () -> Void = {}
        private let writesOutput: Bool
        private let exitGate = AsyncStream<Void>.makeStream()

        init(writesOutput: Bool = true) {
            self.writesOutput = writesOutput
        }

        func finishExiting() {
            exitGate.continuation.finish()
        }

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    onLaunch()
                    runCount += 1
                    continuation.yield(.output(HandBrakeOutput(channel: .standardOutput, text: "Encoding: task 1 of 1, 1.00 %\n")))
                    await stopRequest.waitForRequest()
                    isStopping = true
                    for await _ in exitGate.stream {}

                    if writesOutput, let outputURL = RipTestSupport.outputURL(from: arguments) {
                        try? "late output".write(to: outputURL, atomically: true, encoding: .utf8)
                    }
                    hasExited = true
                    continuation.yield(.ended(.stopped(exitCode: 15)))
                    continuation.finish()
                }
            }
        }
    }

    /// Stands in for a HandBrake that has written any output and exited by
    /// itself, but whose end is only reported after a stop is requested.
    @MainActor
    final class ExitedBeforeStopHandBrakeRunner: HandBrakeRunning {
        private(set) var hasExited = false
        private(set) var outputURL: URL?
        private let exitCode: Int32
        private let writesOutput: Bool

        init(exitCode: Int32, writesOutput: Bool = true) {
            self.exitCode = exitCode
            self.writesOutput = writesOutput
        }

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    outputURL = RipTestSupport.outputURL(from: arguments)
                    if writesOutput, let outputURL {
                        try? "finished output".write(to: outputURL, atomically: true, encoding: .utf8)
                    }
                    hasExited = true
                    await stopRequest.waitForRequest()

                    continuation.yield(.ended(.exited(code: exitCode)))
                    continuation.finish()
                }
            }
        }
    }

    /// Stands in for a HandBrake that never launches, so a file where it would have
    /// written is someone else's. It says so once a stop is requested.
    @MainActor
    final class NeverLaunchedHandBrakeRunner: HandBrakeRunning {
        private(set) var outputURL: URL?
        private let outcome: HandBrakeOutcome
        private let findsAnotherAppsFile: Bool

        init(outcome: HandBrakeOutcome, findsAnotherAppsFile: Bool) {
            self.outcome = outcome
            self.findsAnotherAppsFile = findsAnotherAppsFile
        }

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    outputURL = RipTestSupport.outputURL(from: arguments)
                    await stopRequest.waitForRequest()
                    if findsAnotherAppsFile, let outputURL {
                        try? "another app's file".write(to: outputURL, atomically: true, encoding: .utf8)
                    }

                    continuation.yield(.ended(outcome))
                    continuation.finish()
                }
            }
        }
    }

    @MainActor
    final class ArgumentOutputCreatingHandBrakeRunner: HandBrakeRunning {
        private(set) var outputURLs: [URL] = []

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    continuation.yield(.output(HandBrakeOutput(channel: .standardOutput, text: "Encoding: task 1 of 1, 100.00 %\n")))

                    guard let outputURL = RipTestSupport.outputURL(from: arguments) else {
                        continuation.yield(.ended(.exited(code: 2)))
                        continuation.finish()
                        return
                    }

                    outputURLs.append(outputURL)
                    try? "complete output".write(to: outputURL, atomically: true, encoding: .utf8)
                    continuation.yield(.ended(.exited(code: 0)))
                    continuation.finish()
                }
            }
        }
    }
}
