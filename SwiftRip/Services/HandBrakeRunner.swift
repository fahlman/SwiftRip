//
//  HandBrakeRunner.swift
//  SwiftRip
//

import Foundation

enum HandBrakeOutputChannel: Equatable, Sendable {
    case standardOutput
    case standardError
}

struct HandBrakeOutput: Sendable {
    let channel: HandBrakeOutputChannel
    let text: String
}

enum HandBrakeEvent: Sendable {
    case output(HandBrakeOutput)
    case terminated(exitCode: Int32)
}

protocol HandBrakeRunning: Sendable {
    /// Runs HandBrake until it exits by itself or `stopRequest` ends it. The
    /// stream finishes only once no HandBrake process is left: after
    /// `.terminated`, or without it if the stop came before the launch.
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
                let exitCode = await launchAndWaitForExit(
                    process,
                    outputPipes: outputPipes,
                    stopRequest: stopRequest,
                    outputTasks: &outputTasks,
                    eventContinuation: continuation
                )
                for outputTask in outputTasks {
                    await outputTask.value
                }
                if let exitCode {
                    continuation.yield(.terminated(exitCode: exitCode))
                }
                continuation.finish()
            }
        }
    }

    /// Returns the exit code, or nil if a stop came first and nothing launched.
    private nonisolated func launchAndWaitForExit(
        _ process: Process,
        outputPipes: OutputPipes,
        stopRequest: RipStopRequest,
        outputTasks: inout [Task<Void, Never>],
        eventContinuation: AsyncStream<HandBrakeEvent>.Continuation
    ) async -> Int32? {
        guard !stopRequest.isRequested else { return nil }

        return await withCheckedContinuation { (processContinuation: CheckedContinuation<Int32?, Never>) in
            process.terminationHandler = { terminatedProcess in
                processContinuation.resume(returning: terminatedProcess.terminationStatus)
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
                processContinuation.resume(returning: -1)
            }
        }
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
