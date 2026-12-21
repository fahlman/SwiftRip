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
        let outputURLToCreate: URL?

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                continuation.yield(.output(HandBrakeOutput(channel: .standardOutput, text: "Encoding: task 1 of 1, 100.00 %\n")))

                if let outputURLToCreate {
                    try? "partial-or-complete output".write(to: outputURLToCreate, atomically: true, encoding: .utf8)
                }

                continuation.yield(.ended(.exited(code: exitCode)))
                continuation.finish()
            }
        }
    }

    final class WaitingHandBrakeRunner: HandBrakeRunning {
        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task {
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

    @MainActor
    final class CountingWaitingHandBrakeRunner: HandBrakeRunning {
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

                    continuation.yield(.ended(.stopped(exitCode: 15)))
                    continuation.finish()
                }
            }
        }
    }

    /// Stands in for a HandBrake that is slow to end. Asked to stop, it waits for
    /// `finishExiting()`, and only then writes its output file and exits.
    @MainActor
    final class SlowToExitHandBrakeRunner: HandBrakeRunning {
        private(set) var runCount = 0
        private(set) var isStopping = false
        private(set) var hasExited = false
        private let exitGate = AsyncStream<Void>.makeStream()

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
                    runCount += 1
                    continuation.yield(.output(HandBrakeOutput(channel: .standardOutput, text: "Encoding: task 1 of 1, 1.00 %\n")))
                    await stopRequest.waitForRequest()
                    isStopping = true
                    for await _ in exitGate.stream {}

                    if let outputURL = RipTestSupport.outputURL(from: arguments) {
                        try? "late output".write(to: outputURL, atomically: true, encoding: .utf8)
                    }
                    hasExited = true
                    continuation.yield(.ended(.stopped(exitCode: 15)))
                    continuation.finish()
                }
            }
        }
    }

    /// Stands in for a HandBrake that has written its output and exited by
    /// itself, but whose end isn't reported until `finishDelivery()`.
    @MainActor
    final class SlowToDeliverHandBrakeRunner: HandBrakeRunning {
        private(set) var hasExited = false
        private let exitCode: Int32
        private let deliveryGate = AsyncStream<Void>.makeStream()

        init(exitCode: Int32) {
            self.exitCode = exitCode
        }

        func finishDelivery() {
            deliveryGate.continuation.finish()
        }

        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task { @MainActor in
                    if let outputURL = RipTestSupport.outputURL(from: arguments) {
                        try? "finished output".write(to: outputURL, atomically: true, encoding: .utf8)
                    }
                    hasExited = true
                    for await _ in deliveryGate.stream {}

                    continuation.yield(.ended(.exited(code: exitCode)))
                    continuation.finish()
                }
            }
        }
    }

    /// Stands in for a HandBrake that is stopped before it launches, while
    /// something else writes a file where its output would have gone.
    struct NeverLaunchedHandBrakeRunner: HandBrakeRunning {
        nonisolated func events(
            executablePath: String,
            arguments: [String],
            stopRequest: RipStopRequest
        ) -> AsyncStream<HandBrakeEvent> {
            AsyncStream { continuation in
                Task {
                    await stopRequest.waitForRequest()
                    if let outputURL = RipTestSupport.outputURL(from: arguments) {
                        try? "another app's file".write(to: outputURL, atomically: true, encoding: .utf8)
                    }

                    continuation.yield(.ended(.stoppedBeforeLaunch))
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
