//
//  RipEngine.swift
//  SwiftRip
//

import Foundation

nonisolated struct RipPlan: Sendable {
    let input: DVDVolume
    /// The name asked for, or the next free one. Another app's file can be there by
    /// the time the rip ends.
    let outputURL: URL
    /// Where HandBrake is told to write the movie.
    let movieURL: URL
    let arguments: [String]
}

/// Why HandBrake gave up, as far as a user can do something about it.
nonisolated enum RipFailureCause: Equatable, Sendable {
    case noMovieFound
    case unreadableDisc
    case fullOutputDrive
    case unknown

    var message: String {
        switch self {
        case .noMovieFound:
            return AppStrings.noMovieFound
        case .unreadableDisc:
            return AppStrings.unreadableDVD
        case .fullOutputDrive:
            return AppStrings.outputDriveFull
        case .unknown:
            return AppStrings.ripNotCompleted
        }
    }
}

nonisolated enum RipResult: Sendable {
    /// The movie has parts missing if HandBrake couldn't read all of the disc.
    case completed(exitCode: Int32, movieURL: URL, hasMissingParts: Bool)
    case failed(exitCode: Int32, cause: RipFailureCause, placement: RipPlacement)
    /// The URL is nil if HandBrake left no file.
    case outputValidationFailed(exitCode: Int32, movieURL: URL?, message: String)
    /// The exit code is nil if HandBrake never launched.
    case canceled(exitCode: Int32?, cleanup: RipCleanup)
    case preflightFailed(RipPreflightFailure)
}

nonisolated enum RipEngineEvent: Sendable {
    case encodingStarted
    /// HandBrake has scanned the disc and is writing the movie here.
    case movieStarted(URL)
    /// Text HandBrake printed, for the log. It reports its progress five times a second,
    /// so only the first report of each percent is here.
    case toolOutput(String)
    case progressUpdated(RipProgress)
    case workingFolderKept(message: String)
    case finished(RipResult)
}

/// Why HandBrake wasn't launched.
nonisolated enum RipPreflightFailure: Error, Equatable {
    case missingDisc
    case other(message: String)

    var message: String {
        switch self {
        case .missingDisc:
            return AppStrings.dvdNoLongerAvailable
        case .other(let message):
            return message
        }
    }
}

/// Does a rip's file work. The disc and the output folder can be on a network or
/// sleeping drive, where that takes seconds, so none of it runs on the main actor.
nonisolated struct RipEngine: Sendable {
    private static let unknownExitCode: Int32 = -1

    let configuration: RipConfiguration
    /// Safe to share between tasks: Apple documents file managers as safe on any
    /// thread unless they have a delegate, and SwiftRip never sets one.
    nonisolated(unsafe) let fileManager: FileManager
    let handBrakeRunner: HandBrakeRunning

    @concurrent
    func isAvailable(_ dvd: DVDVolume) async -> Bool {
        dvd.isAvailable(using: fileManager)
    }

    @concurrent
    func makePlan(for input: DVDVolume, outputURL requestedURL: URL) async -> RipPlan {
        let outputURL = OutputURLResolver(fileManager: fileManager).availableURL(for: requestedURL)
        let movieURL = RipWorkingFolder.movieURL(for: outputURL)
        return RipPlan(
            input: input,
            outputURL: outputURL,
            movieURL: movieURL,
            arguments: configuration.handBrakeArguments(input: input, outputURL: movieURL)
        )
    }

    /// Runs one rip. `.finished` comes only once no HandBrake process is left,
    /// including after a stop.
    ///
    /// Getting ready can take a while, and another disc can be in the same place by the
    /// end of it. `isInputStillThere` is asked last, and says whether it's still the disc
    /// that was chosen.
    func events(
        for plan: RipPlan,
        stopRequest: RipStopRequest,
        isInputStillThere: @escaping @MainActor @Sendable () -> Bool
    ) -> AsyncStream<RipEngineEvent> {
        AsyncStream { continuation in
            Task {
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
                    continuation.yield(.finished(.preflightFailed(failure)))
                    continuation.finish()
                    return
                }

                // The runner deals with a stop that came first.
                guard await isInputStillThere() || stopRequest.isRequested else {
                    if let message = workingFolder.removeIfEmpty() {
                        continuation.yield(.workingFolderKept(message: message))
                    }
                    continuation.yield(.finished(.preflightFailed(.missingDisc)))
                    continuation.finish()
                    return
                }

                continuation.yield(.encodingStarted)

                var loggedPercent: Int?
                var diagnostics = HandBrakeDiagnostics()
                var outcome = HandBrakeOutcome.exited(code: Self.unknownExitCode)
                for await event in handBrakeRunner.events(
                    executablePath: configuration.handBrakeCLIPath,
                    arguments: plan.arguments,
                    stopRequest: stopRequest
                ) {
                    switch event {
                    case .output(let output):
                        diagnostics.read(output)
                        guard let progress = HandBrakeProgressParser.progress(from: output.text) else {
                            continuation.yield(.toolOutput(output.text))
                            continue
                        }
                        if loggedPercent == nil {
                            continuation.yield(.movieStarted(workingFolder.movieURL))
                        }
                        if progress.percent != loggedPercent {
                            loggedPercent = progress.percent
                            continuation.yield(.toolOutput(output.text))
                        }
                        continuation.yield(.progressUpdated(progress))
                    case .ended(let handBrakeOutcome):
                        outcome = handBrakeOutcome
                    }
                }

                let result = settleMovie(
                    in: workingFolder,
                    after: outcome,
                    requestedURL: plan.outputURL,
                    diagnostics: diagnostics
                )
                if let message = workingFolder.removeIfEmpty() {
                    continuation.yield(.workingFolderKept(message: message))
                }
                continuation.yield(.finished(result))
                continuation.finish()
            }
        }
    }

    /// Creating the folder is also what shows that the output folder can be written to.
    private func makeWorkingFolder(for plan: RipPlan) -> Result<RipWorkingFolder, RipPreflightFailure> {
        if let message = RipPreflightCheck(configuration: configuration, fileManager: fileManager)
            .failureMessage(outputURL: plan.outputURL) {
            return .failure(.other(message: message))
        }
        guard plan.input.isAvailable(using: fileManager) else { return .failure(.missingDisc) }

        do {
            return .success(try RipWorkingFolder(creatingFolderFor: plan.movieURL, fileManager: fileManager))
        } catch {
            return .failure(.other(message: AppStrings.outputDirectoryNotWritable(
                plan.outputURL.deletingLastPathComponent().path,
                errorDescription: error.localizedDescription
            )))
        }
    }

    /// Moves or deletes the rip's movie, now that no HandBrake process is left. If
    /// HandBrake never launched, a file where it would have written is someone else's.
    private func settleMovie(
        in workingFolder: RipWorkingFolder,
        after outcome: HandBrakeOutcome,
        requestedURL: URL,
        diagnostics: HandBrakeDiagnostics
    ) -> RipResult {
        switch outcome {
        case .exited(let exitCode):
            // Only a finished movie gets the name of one.
            let isFinished = exitCode == 0 && !workingFolder.hasEmptyMovie
            return result(
                exitCode: exitCode,
                placement: workingFolder.moveMovie(
                    to: isFinished ? requestedURL : OutputURLResolver.incompleteURL(for: requestedURL)
                ),
                requestedURL: requestedURL,
                diagnostics: diagnostics
            )
        case .stopped(let exitCode):
            return .canceled(exitCode: exitCode, cleanup: workingFolder.deleteMovie())
        case .stoppedBeforeLaunch:
            return .canceled(exitCode: nil, cleanup: .noMovie)
        case .launchFailed:
            return .failed(exitCode: Self.unknownExitCode, cause: .unknown, placement: .noMovie)
        }
    }

    private func result(
        exitCode: Int32,
        placement: RipPlacement,
        requestedURL: URL,
        diagnostics: HandBrakeDiagnostics
    ) -> RipResult {
        guard exitCode == 0 else {
            return .failed(
                exitCode: exitCode,
                cause: diagnostics.failureCause(exitCode: exitCode),
                placement: placement
            )
        }

        switch placement {
        case .moved(let movieURL):
            if let message = RipPostflightCheck(fileManager: fileManager).failureMessage(outputURL: movieURL) {
                return .outputValidationFailed(exitCode: exitCode, movieURL: movieURL, message: message)
            }
            return .completed(exitCode: exitCode, movieURL: movieURL, hasMissingParts: diagnostics.hasMissingParts)
        case let .notMoved(movieURL, message):
            return .outputValidationFailed(exitCode: exitCode, movieURL: movieURL, message: message)
        case .noMovie:
            return .outputValidationFailed(
                exitCode: exitCode,
                movieURL: nil,
                message: AppStrings.outputFileMissing(requestedURL.path)
            )
        }
    }
}
