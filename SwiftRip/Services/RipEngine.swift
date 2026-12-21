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
    /// Where HandBrake is told to write the movie.
    let movieURL: URL
    let session: RipSession
    let arguments: [String]
}

enum RipResult: Sendable {
    case completed(exitCode: Int32, movieURL: URL)
    /// The URL is nil if HandBrake left no file.
    case failed(exitCode: Int32, movieURL: URL?)
    case outputValidationFailed(exitCode: Int32, movieURL: URL?, message: String)
    /// The exit code is nil if HandBrake never launched.
    case canceled(exitCode: Int32?, cleanup: RipCleanup)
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
    case encodingStarted(DVDVolume, movieURL: URL)
    case toolOutput(RipToolOutput)
    case progressUpdated(HandBrakeProgressUpdate)
    case movieNotMoved(errorDescription: String)
    case finished(RipResult)
}

private nonisolated struct RipPreflightFailure: Error {
    let message: String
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
                    continuation.yield(.finished(.canceled(exitCode: nil, cleanup: .noMovie)))
                    continuation.finish()
                    return
                }

                let workingFolder: RipWorkingFolder
                switch makeWorkingFolder(for: plan) {
                case .success(let folder):
                    workingFolder = folder
                case .failure(let failure):
                    continuation.yield(.preflightFailed(message: failure.message))
                    continuation.yield(.finished(.preflightFailed(message: failure.message)))
                    continuation.finish()
                    return
                }

                continuation.yield(.encodingStarted(request.input, movieURL: workingFolder.movieURL))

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

                switch outcome {
                case .exited(let exitCode):
                    let placement = workingFolder.moveMovie(to: request.outputURL)
                    if case .notMoved(_, let errorDescription) = placement {
                        continuation.yield(.movieNotMoved(errorDescription: errorDescription))
                    }
                    continuation.yield(.finished(result(
                        forExitCode: exitCode,
                        movieURL: placement.movieURL,
                        requestedURL: request.outputURL
                    )))
                case .stopped(let exitCode):
                    continuation.yield(.finished(.canceled(exitCode: exitCode, cleanup: workingFolder.deleteMovie())))
                case .stoppedBeforeLaunch:
                    workingFolder.deleteIfEmpty()
                    continuation.yield(.finished(.canceled(exitCode: nil, cleanup: .noMovie)))
                }
                continuation.finish()
            }
        }
    }

    private func makePlan(for request: RipRequest) -> RipPlan {
        let movieURL = RipWorkingFolder.movieURL(for: request.outputURL)
        let arguments = configuration.handBrakeArguments(input: request.input, outputURL: movieURL)
        let session = RipSession(
            input: request.input,
            outputURL: request.outputURL,
            arguments: arguments,
            logDirectoryURL: request.logDirectoryURL,
            executablePath: configuration.handBrakeCLIPath,
            libdvdcssPath: configuration.libdvdcssPath,
            presetURL: configuration.presetURL
        )

        return RipPlan(request: request, movieURL: movieURL, session: session, arguments: arguments)
    }

    /// Creating the folder is also what shows that the output folder can be written to.
    private func makeWorkingFolder(for plan: RipPlan) -> Result<RipWorkingFolder, RipPreflightFailure> {
        let outputURL = plan.request.outputURL
        if let message = RipPreflightCheck(configuration: configuration, fileManager: fileManager)
            .failureMessage(outputURL: outputURL) {
            return .failure(RipPreflightFailure(message: message))
        }

        do {
            return .success(try RipWorkingFolder(creatingFolderFor: plan.movieURL, fileManager: fileManager))
        } catch {
            return .failure(RipPreflightFailure(message: AppStrings.outputDirectoryNotWritable(
                outputURL.deletingLastPathComponent().path,
                errorDescription: error.localizedDescription
            )))
        }
    }

    private func result(forExitCode exitCode: Int32, movieURL: URL?, requestedURL: URL) -> RipResult {
        guard exitCode == 0 else {
            return .failed(exitCode: exitCode, movieURL: movieURL)
        }

        guard let movieURL else {
            return .outputValidationFailed(
                exitCode: exitCode,
                movieURL: nil,
                message: AppStrings.outputFileMissing(requestedURL.path)
            )
        }

        if let postflightFailure = RipPostflightCheck(fileManager: fileManager)
            .failureMessage(outputURL: movieURL) {
            return .outputValidationFailed(exitCode: exitCode, movieURL: movieURL, message: postflightFailure)
        }

        return .completed(exitCode: exitCode, movieURL: movieURL)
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
