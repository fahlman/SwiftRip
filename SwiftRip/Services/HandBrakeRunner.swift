//
//  HandBrakeRunner.swift
//  SwiftRip
//

import Darwin
import Dispatch
import Foundation

nonisolated enum HandBrakeOutputChannel: Equatable, Sendable {
    case standardOutput
    case standardError
}

nonisolated struct HandBrakeOutput: Sendable {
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
    /// The disc was gone before it launched, so it wrote nothing.
    case discGoneBeforeLaunch
    /// It couldn't be launched, so it wrote nothing.
    case launchFailed
}

nonisolated enum HandBrakeEvent: Sendable {
    case output(HandBrakeOutput)
    case ended(HandBrakeOutcome)
}

protocol HandBrakeRunning: Sendable {
    /// Runs HandBrake until it exits by itself or `stopRequest` ends it, or doesn't
    /// launch it if `stopRequest` says so. The stream ends with `.ended`, once no
    /// HandBrake process is left.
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
        // Nothing below waits for anything before the launch.
        if let outcome = stopRequest.outcomeInsteadOfLaunch { return outcome }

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
        guard process.terminationReason == .uncaughtSignal else { return .exited(code: code) }
        if stopRequest.isRequested, code == SIGTERM { return .stopped(exitCode: code) }

        // A crash gives a signal's number, which could pass for one of HandBrake's own
        // exit codes. Shells add 128 to tell them apart.
        return .exited(code: 128 + code)
    }

    private nonisolated static func forwardOutput(
        from outputHandle: FileHandle,
        channel: HandBrakeOutputChannel,
        continuation: AsyncStream<HandBrakeEvent>.Continuation
    ) async {
        var buffer = Data()

        do {
            for try await chunk in chunks(from: outputHandle) {
                for byte in chunk {
                    buffer.append(byte)

                    if byte == Self.lineFeed || byte == Self.carriageReturn || buffer.count >= Self.outputBufferLimit {
                        flushOutputBuffer(&buffer, channel: channel, continuation: continuation)
                    }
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

    /// Reads whatever has arrived, until the process closes its end.
    ///
    /// This isn't `FileHandle.bytes`: with enough silent processes to wait for, it
    /// stops reading from the others too, even output that has already arrived.
    private nonisolated static func chunks(from outputHandle: FileHandle) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let queue = DispatchQueue(label: "HandBrakeCLI output")
            let pipe = DispatchIO(
                type: .stream,
                fileDescriptor: outputHandle.fileDescriptor,
                queue: queue
            ) { _ in
                // The handle closes the pipe when it's released, so keep it until now.
                withExtendedLifetime(outputHandle) {}
            }
            pipe.setLimit(lowWater: 1)
            pipe.read(offset: 0, length: .max, queue: queue) { isDone, data, errorCode in
                if let data, !data.isEmpty {
                    continuation.yield(Data(data))
                }

                if errorCode != 0 {
                    continuation.finish(throwing: POSIXError(POSIXErrorCode(rawValue: errorCode) ?? .EIO))
                } else if isDone {
                    continuation.finish()
                }
            }
        }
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
