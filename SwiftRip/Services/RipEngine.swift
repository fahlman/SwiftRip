//
//  RipEngine.swift
//  SwiftRip
//

import Foundation

struct RipRequest: Sendable {
    let input: DVDVolume
    let outputURL: URL
    let logDirectoryURL: URL
}

struct RipPlan: Sendable {
    let request: RipRequest
    let session: RipSession
    let arguments: [String]
}

enum RipResult: Sendable {
    case completed(exitCode: Int32, outputURL: URL)
    case failed(exitCode: Int32, outputURL: URL)
    case outputValidationFailed(exitCode: Int32, outputURL: URL, message: String)
    /// The exit code is nil if HandBrake never launched.
    case canceled(exitCode: Int32?)
    case preflightFailed(message: String)
}

enum RipToolOutputChannel: Equatable, Sendable {
    case standardOutput
    case standardError
}

struct RipToolOutput: Sendable {
    let channel: RipToolOutputChannel
    let text: String
}

enum RipEngineEvent: Sendable {
    case sessionPrepared(RipPlan)
    case preflightFailed(message: String)
    case encodingStarted(DVDVolume)
    case toolOutput(RipToolOutput)
    case progressUpdated(HandBrakeProgressUpdate)
    case finished(RipResult)
}

struct RipEngine: Sendable {
    let configuration: RipConfiguration
    let fileManager: FileManager
    let handBrakeRunner: HandBrakeRunning

    /// Runs one rip. `.finished` comes only once no HandBrake process is left,
    /// including after a stop.
    func events(for request: RipRequest, stopRequest: RipStopRequest) -> AsyncStream<RipEngineEvent> {
        AsyncStream { continuation in
            Task {
                let plan = makePlan(for: request)
                continuation.yield(.sessionPrepared(plan))

                if stopRequest.isRequested {
                    continuation.yield(.finished(.canceled(exitCode: nil)))
                    continuation.finish()
                    return
                }

                if let preflightFailure = RipPreflightCheck(
                    configuration: configuration,
                    fileManager: fileManager
                ).failureMessage(outputURL: request.outputURL) {
                    continuation.yield(.preflightFailed(message: preflightFailure))
                    continuation.yield(.finished(.preflightFailed(message: preflightFailure)))
                    continuation.finish()
                    return
                }

                continuation.yield(.encodingStarted(request.input))

                var outcome = HandBrakeOutcome.exited(code: -1)
                for await event in handBrakeRunner.events(
                    executablePath: configuration.handBrakeCLIPath,
                    arguments: plan.arguments,
                    stopRequest: stopRequest
                ) {
                    switch event {
                    case .output(let output):
                        let toolOutput = RipToolOutput(handBrakeOutput: output)
                        continuation.yield(.toolOutput(toolOutput))
                        if let progress = HandBrakeProgressParser.progressUpdate(from: output.text) {
                            continuation.yield(.progressUpdated(progress))
                        }
                    case .ended(let handBrakeOutcome):
                        outcome = handBrakeOutcome
                    }
                }

                continuation.yield(.finished(result(for: outcome, session: plan.session)))
                continuation.finish()
            }
        }
    }

    private func makePlan(for request: RipRequest) -> RipPlan {
        let workingFile = RipWorkingFile(for: request.outputURL)
        let arguments = configuration.handBrakeArguments(input: request.input, outputURL: workingFile.url)
        let session = RipSession(
            input: request.input,
            outputURL: request.outputURL,
            workingFile: workingFile,
            arguments: arguments,
            logDirectoryURL: request.logDirectoryURL,
            executablePath: configuration.handBrakeCLIPath,
            libdvdcssPath: configuration.libdvdcssPath,
            presetURL: configuration.presetURL
        )

        return RipPlan(request: request, session: session, arguments: arguments)
    }

    private func result(for outcome: HandBrakeOutcome, session: RipSession) -> RipResult {
        switch outcome {
        case .exited(let code):
            return result(forExitCode: code, session: session)
        case .stopped(let exitCode):
            return .canceled(exitCode: exitCode)
        case .stoppedBeforeLaunch:
            return .canceled(exitCode: nil)
        }
    }

    private func result(forExitCode exitCode: Int32, session: RipSession) -> RipResult {
        let movedURL = session.workingFile.moveIntoPlace(at: session.outputURL, fileManager: fileManager)
        let outputURL = movedURL ?? session.outputURL

        guard exitCode == 0 else {
            return .failed(exitCode: exitCode, outputURL: outputURL)
        }

        // Another app's file can be at the movie's name even if HandBrake made none.
        guard movedURL != nil else {
            return .outputValidationFailed(
                exitCode: exitCode,
                outputURL: outputURL,
                message: AppStrings.outputFileMissing(outputURL.path)
            )
        }

        if let postflightFailure = RipPostflightCheck(fileManager: fileManager)
            .failureMessage(outputURL: outputURL) {
            return .outputValidationFailed(exitCode: exitCode, outputURL: outputURL, message: postflightFailure)
        }

        return .completed(exitCode: exitCode, outputURL: outputURL)
    }
}

private extension RipToolOutput {
    init(handBrakeOutput: HandBrakeOutput) {
        self.channel = RipToolOutputChannel(handBrakeOutput.channel)
        self.text = handBrakeOutput.text
    }
}

private extension RipToolOutputChannel {
    init(_ handBrakeOutputChannel: HandBrakeOutputChannel) {
        switch handBrakeOutputChannel {
        case .standardOutput:
            self = .standardOutput
        case .standardError:
            self = .standardError
        }
    }
}
