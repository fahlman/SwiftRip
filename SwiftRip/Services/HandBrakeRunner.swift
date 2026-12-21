//
//  HandBrakeRunner.swift
//  SwiftRip
//

import Darwin
import Foundation

enum HandBrakeOutputChannel: Equatable, Sendable {
    case standardOutput
    case standardError
}

struct HandBrakeOutput: Sendable {
    let channel: HandBrakeOutputChannel
    let text: String
}

/// How a HandBrake run ended. It's settled when the process exits, so a stop
/// that comes while the last output is still being read changes nothing.
nonisolated enum HandBrakeOutcome: Equatable, Sendable {
    /// It ended by itself.
    case exited(code: Int32)
    /// A stop ended it while it was running.
    case stopped(exitCode: Int32)
    /// A stop came first, so it never launched and wrote nothing.
    case stoppedBeforeLaunch
    /// It couldn't be launched, so it wrote nothing.
    case launchFailed
}

enum HandBrakeEvent: Sendable {
    case output(HandBrakeOutput)
    case ended(HandBrakeOutcome)
}

protocol HandBrakeRunning: Sendable {
    /// Runs HandBrake until it exits by itself or `stopRequest` ends it. The
    /// stream ends with `.ended`, once no HandBrake process is left.
    nonisolated func events(
        executablePath: String,
        arguments: [String],
        stopRequest: RipStopRequest
    ) -> AsyncStream<HandBrakeEvent>
}

struct ProcessHandBrakeRunner: HandBrakeRunning {
    private nonisolated static let lineFeed: UInt8 = 10
    private nonisolated static let carriageReturn: UInt8 = 13
    private nonisolated static let outputBufferLimit = 4_096

    private struct OutputPipes {
        let standardOutput: Pipe
        let standardError: Pipe
    }

    nonisolated func events(
        executablePath: String,
        arguments: [String],
        stopRequest: RipStopRequest
    ) -> AsyncStream<HandBrakeEvent> {
        let executableURL = URL(fileURLWithPath: executablePath)
        let macOSDirectoryURL = executableURL.deletingLastPathComponent()
        let process = makeProcess(
            executableURL: executableURL,
            arguments: arguments,
            currentDirectoryURL: macOSDirectoryURL
        )
        let outputPipes = makeOutputPipes(for: process)

        return run(process, outputPipes: outputPipes, stopRequest: stopRequest)
    }

    private nonisolated func makeProcess(
        executableURL: URL,
        arguments: [String],
        currentDirectoryURL: URL
    ) -> Process {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.currentDirectoryURL = currentDirectoryURL
        return process
    }

    private nonisolated func makeOutputPipes(for process: Process) -> OutputPipes {
        let standardOutput = Pipe()
        let standardError = Pipe()
        process.standardOutput = standardOutput
        process.standardError = standardError
        return OutputPipes(standardOutput: standardOutput, standardError: standardError)
    }

    private nonisolated func run(
        _ process: Process,
        outputPipes: OutputPipes,
        stopRequest: RipStopRequest
    ) -> AsyncStream<HandBrakeEvent> {
        AsyncStream { continuation in
            Task {
                var outputTasks: [Task<Void, Never>] = []
                let outcome = await launchAndWaitForExit(
                    process,
                    outputPipes: outputPipes,
                    stopRequest: stopRequest,
                    outputTasks: &outputTasks,
                    eventContinuation: continuation
                )
                for outputTask in outputTasks {
                    await outputTask.value
                }
                continuation.yield(.ended(outcome))
                continuation.finish()
            }
        }
    }

    private nonisolated func launchAndWaitForExit(
        _ process: Process,
        outputPipes: OutputPipes,
        stopRequest: RipStopRequest,
        outputTasks: inout [Task<Void, Never>],
        eventContinuation: AsyncStream<HandBrakeEvent>.Continuation
    ) async -> HandBrakeOutcome {
        guard !stopRequest.isRequested else { return .stoppedBeforeLaunch }

        return await withCheckedContinuation { processContinuation in
            process.terminationHandler = { exitedProcess in
                processContinuation.resume(returning: Self.outcome(of: exitedProcess, stopRequest: stopRequest))
            }

            do {
                try process.run()
                stopRequest.onRequest { process.terminate() }
                outputTasks = [
                    Task {
                        await Self.forwardOutput(
                            from: outputPipes.standardOutput.fileHandleForReading,
                            channel: .standardOutput,
                            continuation: eventContinuation
                        )
                    },
                    Task {
                        await Self.forwardOutput(
                            from: outputPipes.standardError.fileHandleForReading,
                            channel: .standardError,
                            continuation: eventContinuation
                        )
                    }
                ]
            } catch {
                process.terminationHandler = nil
                eventContinuation.yield(.output(HandBrakeOutput(
                    channel: .standardError,
                    text: "\(AppStrings.handBrakeLaunchFailed(error.localizedDescription))\n"
                )))
                processContinuation.resume(returning: .launchFailed)
            }
        }
    }

    /// macOS reports what ended the process. A stop counts only if its signal
    /// did, not if HandBrake was already finishing by itself when it arrived.
    /// HandBrakeCLI doesn't handle this signal, so it can't exit any other way.
    private nonisolated static func outcome(of process: Process, stopRequest: RipStopRequest) -> HandBrakeOutcome {
        let code = process.terminationStatus
        let wasStopped = stopRequest.isRequested
            && process.terminationReason == .uncaughtSignal
            && code == SIGTERM

        return wasStopped ? .stopped(exitCode: code) : .exited(code: code)
    }

    private nonisolated static func forwardOutput(
        from outputHandle: FileHandle,
        channel: HandBrakeOutputChannel,
        continuation: AsyncStream<HandBrakeEvent>.Continuation
    ) async {
        var buffer = Data()

        do {
            for try await byte in outputHandle.bytes {
                buffer.append(byte)

                if byte == Self.lineFeed || byte == Self.carriageReturn || buffer.count >= Self.outputBufferLimit {
                    flushOutputBuffer(&buffer, channel: channel, continuation: continuation)
                }
            }
        } catch {
            continuation.yield(.output(HandBrakeOutput(
                channel: .standardError,
                text: "\(AppStrings.handBrakeOutputReadFailed(error.localizedDescription))\n"
            )))
        }

        flushOutputBuffer(&buffer, channel: channel, continuation: continuation)
    }

    private nonisolated static func flushOutputBuffer(
        _ buffer: inout Data,
        channel: HandBrakeOutputChannel,
        continuation: AsyncStream<HandBrakeEvent>.Continuation
    ) {
        guard !buffer.isEmpty else { return }

        let text = String(decoding: buffer, as: UTF8.self)
        continuation.yield(.output(HandBrakeOutput(channel: channel, text: text)))
        buffer.removeAll(keepingCapacity: true)
    }
}
