//
//  RipViewModel.swift
//  SwiftRip
//

import Foundation
import Observation

/// What came of asking for a rip, for whoever asked.
enum RipStartResult: Equatable {
    /// Nothing started: no disc is selected, or another rip is under way.
    case ignored
    /// Nothing started, because there's no output folder that can be opened.
    case needsOutputDirectory
    /// The rip finished, or ended as the user asked.
    case ended
    /// The rip couldn't start or failed, and the user should be told why.
    case failed(message: String)
}

/// Runs rips and holds what the main window shows. The window reads `state`'s
/// properties from here directly.
@MainActor
@Observable
@dynamicMemberLookup
final class RipViewModel {
    private enum RipFinishOutcome {
        case completed(revealOutput: @MainActor @Sendable (URL) -> Void)
        case failed(RipPlacement)
        case outputValidationFailed(message: String)

        var logOutcome: String {
            switch self {
            case .completed:
                return AppStrings.ripLogOutcomeCompleted
            case .failed, .outputValidationFailed:
                return AppStrings.ripLogOutcomeFailed
            }
        }
    }

    private var state = RipLifecycleState()

    private let environment: RipEnvironment
    private let outputFilenameFormatter: OutputFilenameFormatter
    private let outputURLResolver: OutputURLResolver
    private let ripEngine: RipEngine

    @ObservationIgnored
    private var ripTask: Task<RipStartResult, Never>?
    @ObservationIgnored
    private var activeStopRequest: RipStopRequest?
    @ObservationIgnored
    private var isClosingOrQuitting = false
    @ObservationIgnored
    private var selectedDVDInputAccess: (any DVDInputAccess)?
    @ObservationIgnored
    private var activeLog: RipLog?
    @ObservationIgnored
    private var encodingStartedAt: Date?

    init(environment: RipEnvironment = .production) {
        self.environment = environment
        self.outputFilenameFormatter = OutputFilenameFormatter(dateProvider: environment.dateProvider)
        self.outputURLResolver = OutputURLResolver(fileManager: environment.fileManager)
        self.ripEngine = RipEngine(
            configuration: environment.configuration,
            fileManager: environment.fileManager,
            handBrakeRunner: environment.handBrakeRunner
        )
    }

    subscript<Value>(dynamicMember keyPath: KeyPath<RipLifecycleState, Value>) -> Value {
        state[keyPath: keyPath]
    }

    var dvdDisplayName: String {
        state.selectedDVDName ?? AppStrings.noValidDVDTitle
    }

    var defaultOutputDirectory: URL {
        environment.appSettings.outputDirectoryURL
    }

    var needsOutputDirectoryPermission: Bool {
        environment.appSettings.needsOutputDirectoryPermission
    }

    var hasAcknowledgedCurrentUsageNotice: Bool {
        environment.appSettings.hasAcknowledgedCurrentUsageNotice
    }

    @discardableResult
    func chooseDVD(at url: URL) -> Bool {
        guard !state.isEncoding else { return false }

        let access = environment.dvdInputAccessProvider.startAccessingDVD(at: url)

        guard isValidDVD(at: url) else {
            access.stopAccessing()
            clearDVDSelection(statusMessage: AppStrings.chooseVideoTSFolder(directoryName: DVDVolume.videoTSDirectoryName))
            return false
        }

        replaceDVDInputAccess(with: access)
        selectDVD(DVDVolume(url: url))
        return true
    }

    func setOutputDirectory(_ url: URL) throws {
        try environment.appSettings.setOutputDirectory(url)

        if let selectedDVD = state.selectedDVD {
            selectDVD(selectedDVD)
        }
    }

    func acknowledgeCurrentUsageNotice() {
        environment.appSettings.acknowledgeCurrentUsageNotice()
    }

    func selectDVD(_ dvd: DVDVolume) {
        guard !state.isEncoding else { return }

        state.selectDVD(
            dvd,
            outputURL: availableOutputURL(for: dvd, in: defaultOutputDirectory),
            statusMessage: AppStrings.readyToRip(dvd.name)
        )
    }

    /// Runs a rip to its end. Only the caller whose request started it hears how
    /// it went.
    @discardableResult
    func startRip(revealOutput: @escaping @MainActor @Sendable (URL) -> Void) async -> RipStartResult {
        guard !state.isEncoding, ripTask == nil else { return .ignored }

        let stopRequest = RipStopRequest()
        let task = Task { [weak self] in
            guard let self else { return RipStartResult.ended }
            return await self.performRip(stopRequest: stopRequest, revealOutput: revealOutput)
        }

        activeStopRequest = stopRequest
        ripTask = task
        let result = await task.value
        // Closing or quitting goes ahead, so there's no window to show a failure in.
        let isAnyoneLeftToTell = !isClosingOrQuitting
        ripTask = nil
        activeStopRequest = nil
        isClosingOrQuitting = false
        return isAnyoneLeftToTell ? result : .ended
    }

    /// Asks the active rip to stop. It stays active, holding its disc and output
    /// folder, until HandBrake has exited and the incomplete file is deleted.
    func cancelRip() {
        activeStopRequest?.request()
    }

    /// Stops the active rip, if there is one, and returns once it has ended, so
    /// closing or quitting can't leave HandBrake running.
    func stopRipForWindowCloseOrAppQuit() async {
        if let ripTask {
            isClosingOrQuitting = true
            cancelRip()
            _ = await ripTask.value
        }
        clearDVDInputAccess()
    }

    func ejectCompletedDVD() {
        guard state.canEjectCompletedDVD, let selectedDVD = state.selectedDVD else { return }

        do {
            try environment.dvdDeviceEjector.ejectDVD(at: selectedDVD.url)
        } catch {
            state.statusMessage = error.localizedDescription
            return
        }

        clearDVDSelection()
    }

    /// The output file a rip of `dvd` would create now, numbered if that name is taken.
    private func availableOutputURL(for dvd: DVDVolume, in directory: URL) -> URL {
        let outputName = outputFilenameFormatter.outputName(
            for: dvd.name,
            format: environment.appSettings.outputFilenameFormat
        )
        return outputURLResolver.availableURL(for: directory.appendingPathComponent(outputName))
    }

    private func clearDVDSelection(statusMessage: String = AppStrings.initialStatusMessage) {
        clearDVDInputAccess()
        state.clearDVDSelection(statusMessage: statusMessage)
    }

    private func replaceDVDInputAccess(with access: any DVDInputAccess) {
        clearDVDInputAccess()
        selectedDVDInputAccess = access
    }

    private func clearDVDInputAccess() {
        selectedDVDInputAccess?.stopAccessing()
        selectedDVDInputAccess = nil
    }

    private func performRip(
        stopRequest: RipStopRequest,
        revealOutput: @escaping @MainActor @Sendable (URL) -> Void
    ) async -> RipStartResult {
        guard let selectedDVD = state.selectedDVD else { return .ignored }

        // Only a folder that actually opened will do. The one shown, or Movies,
        // could be somewhere the user didn't choose.
        guard let directoryAccess = environment.appSettings.startAccessingOutputDirectory() else {
            return .needsOutputDirectory
        }
        defer {
            directoryAccess.stopAccessing()
            activeLog = nil
        }

        let outputURL = availableOutputURL(for: selectedDVD, in: directoryAccess.url)
        state.beginPreflight(outputURL: outputURL)

        let request = RipRequest(input: selectedDVD, outputURL: outputURL)

        var result = RipStartResult.ended
        for await event in ripEngine.events(for: request, stopRequest: stopRequest) {
            await handleRipEngineEvent(event, revealOutput: revealOutput)

            // Read as the rip ends, before the user can choose another disc.
            if case .finished = event, let failureMessage = state.failureMessage {
                result = .failed(message: failureMessage)
            }
        }
        return result
    }

    private func handleRipEngineEvent(
        _ event: RipEngineEvent,
        revealOutput: @escaping @MainActor @Sendable (URL) -> Void
    ) async {
        switch event {
        case .sessionPrepared(let plan):
            await beginRipSession(plan)
        case .encodingStarted(let dvd):
            await beginEncoding(dvd)
        case .movieStarted(let movieURL):
            state.movieURL = movieURL
        case .toolOutput(let output):
            await activeLog?.append(output.text)
        case .progressUpdated(let progress):
            state.updateProgress(
                progress.value,
                remainingTime: progress.remainingTime ?? estimatedRemainingTime(for: progress.value)
            )
        case .workingFolderKept(let message):
            await activeLog?.appendParagraph(message)
        case .finished(let result):
            await finishRip(result, revealOutput: revealOutput)
        }
    }

    private func beginRipSession(_ plan: RipPlan) async {
        let log = await RipLog(
            plan: plan,
            configuration: environment.configuration,
            directoryURL: environment.logDirectoryURL,
            now: environment.dateProvider
        )
        activeLog = log

        let request = plan.request
        state.logFileURL = log.url
        state.statusMessage = AppStrings.readyToRip(request.input.name)

        await log.appendParagraph(AppStrings.ripLogSelectedDVD(request.input.name))
        await log.appendLine(AppStrings.ripLogOutputFile(request.outputURL.path))
    }

    private func beginEncoding(_ selectedDVD: DVDVolume) async {
        await activeLog?.appendParagraph(AppStrings.ripLogStartedRipping(selectedDVD.name))
        encodingStartedAt = environment.dateProvider()
        state.beginEncoding(statusMessage: AppStrings.ripping(selectedDVD.name))
    }

    private func estimatedRemainingTime(for progress: Double) -> TimeInterval? {
        guard progress > 0.01, progress < 1, let encodingStartedAt else { return nil }

        let elapsedTime = environment.dateProvider().timeIntervalSince(encodingStartedAt)
        guard elapsedTime >= 10 else { return nil }

        return elapsedTime * ((1 - progress) / progress)
    }

    private func finishRip(
        _ result: RipResult,
        revealOutput: @escaping @MainActor @Sendable (URL) -> Void
    ) async {
        switch result {
        case let .completed(exitCode, movieURL):
            await finishRipWithOutputPreserved(
                movieURL: movieURL,
                exitCode: exitCode,
                outcome: .completed(revealOutput: revealOutput)
            )
        case let .failed(exitCode, placement):
            await finishRipWithOutputPreserved(
                movieURL: placement.movieURL,
                exitCode: exitCode,
                outcome: .failed(placement)
            )
        case let .outputValidationFailed(exitCode, movieURL, message):
            await finishRipWithOutputPreserved(
                movieURL: movieURL,
                exitCode: exitCode,
                outcome: .outputValidationFailed(message: message)
            )
        case let .canceled(exitCode, cleanup):
            await finishCanceledRip(exitCode: exitCode, cleanup: cleanup)
        case .preflightFailed(let message):
            await savePreflightFailure(message)
        }
    }

    private func finishRipWithOutputPreserved(
        movieURL: URL?,
        exitCode: Int32,
        outcome: RipFinishOutcome
    ) async {
        // Without a file, all there is to name is the one that was asked for.
        guard let outputURL = movieURL ?? state.outputURL else { return }

        state.movieURL = movieURL
        await appendOutputPreservationLog(outputURL: outputURL, outcome: outcome)

        if case .completed = outcome {
            notifyRipCompleted(outputURL: outputURL)
        }

        await activeLog?.appendOutcome(outcome.logOutcome)
        await activeLog?.appendExitCode(exitCode)
        finishRipState(
            outputURL: outputURL,
            exitCode: exitCode,
            outcome: outcome,
            logStatus: await logStatus()
        )
    }

    private func appendOutputPreservationLog(outputURL: URL, outcome: RipFinishOutcome) async {
        switch outcome {
        case .completed:
            await activeLog?.appendParagraph(AppStrings.ripLogRipCompletedSuccessfully())
            await activeLog?.appendLine(AppStrings.ripLogCompletedOutputProtected(outputURL.path))
        case .failed(.noMovie):
            await activeLog?.appendParagraph(AppStrings.outputFileMissing(outputURL.path))
        case .failed(let placement):
            await activeLog?.appendParagraph(AppStrings.ripLogRipFailedOutputPreserved())
            await activeLog?.appendLine(AppStrings.ripLogOutputPreserved(outputURL.path))
            if case let .notMoved(_, message) = placement {
                await activeLog?.appendLine(message)
            }
        case .outputValidationFailed(let message):
            await activeLog?.appendParagraph(AppStrings.ripLogOutputValidationFailed())
            await activeLog?.appendLine(message)
        }
    }

    private func finishRipState(
        outputURL: URL,
        exitCode: Int32,
        outcome: RipFinishOutcome,
        logStatus: String
    ) {
        switch outcome {
        case .completed(let revealOutput):
            let statusMessage = "\(AppStrings.done(outputPath: outputURL.path)) \(logStatus)"
            state.markCompleted(statusMessage: statusMessage)
            clearDVDInputAccess()
            if environment.appSettings.shouldRevealCompletedFile {
                revealOutput(outputURL)
            }
            if environment.appSettings.shouldAutoEjectAfterSuccessfulRip {
                ejectCompletedDVD()
            }
        case .failed(let placement):
            notifyRipFailed(outputURL: outputURL, exitCode: exitCode)
            var statusMessage = AppStrings.handBrakeFailed(exitCode: exitCode)
            if case let .notMoved(_, message) = placement {
                statusMessage += " \(message)"
            }
            markFailed(statusMessage, logStatus: logStatus)
        case .outputValidationFailed(let message):
            notifyRipFailed(outputURL: outputURL, message: message)
            markFailed(message, logStatus: logStatus)
        }
    }

    private func notifyRipCompleted(outputURL: URL) {
        environment.ripNotifier.notifyRipCompleted(
            outputURL: outputURL,
            sound: environment.appSettings.completionSound,
            isNotificationEnabled: environment.appSettings.isCompletionNotificationEnabled
        ) { [weak self] message in
            Task { @MainActor in
                await self?.activeLog?.appendParagraph(message)
            }
        }
    }

    private func notifyRipFailed(outputURL: URL, exitCode: Int32) {
        environment.ripNotifier.notifyRipFailed(
            outputURL: outputURL,
            exitCode: exitCode,
            isNotificationEnabled: environment.appSettings.isCompletionNotificationEnabled
        ) { [weak self] message in
            Task { @MainActor in
                await self?.activeLog?.appendParagraph(message)
            }
        }
    }

    private func notifyRipFailed(outputURL: URL, message: String) {
        environment.ripNotifier.notifyRipFailed(
            outputURL: outputURL,
            message: message,
            isNotificationEnabled: environment.appSettings.isCompletionNotificationEnabled
        ) { [weak self] message in
            Task { @MainActor in
                await self?.activeLog?.appendParagraph(message)
            }
        }
    }

    private func isValidDVD(at url: URL) -> Bool {
        let videoTSURL = url.appendingPathComponent(DVDVolume.videoTSDirectoryName, isDirectory: true)
        var isDirectory: ObjCBool = false

        return environment.fileManager.fileExists(atPath: videoTSURL.path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private func finishCanceledRip(exitCode: Int32?, cleanup: RipCleanup) async {
        if let exitCode {
            await activeLog?.appendExitCode(exitCode)
        }

        await activeLog?.appendParagraph(AppStrings.ripLogUserRequestedStop())

        var cleanupFailure: String?
        switch cleanup {
        case .noMovie:
            state.movieURL = nil
        case .deletedMovie(let movieURL):
            state.movieURL = nil
            await activeLog?.appendParagraph(AppStrings.ripLogDeletedIncompleteOutputFile(movieURL.path))
        case let .notDeleted(movieURL, message):
            state.movieURL = movieURL
            await activeLog?.appendParagraph(message)
            cleanupFailure = message
        }

        await activeLog?.appendParagraph(AppStrings.ripLogRipStoppedByUser)
        await activeLog?.appendOutcome(AppStrings.ripLogOutcomeCanceled)
        if let cleanupFailure {
            // Stopping normally says nothing, but here a file is left that the user
            // should know about.
            markFailed("\(AppStrings.ripStopped) \(cleanupFailure)", logStatus: await logStatus())
        } else {
            state.markCanceled(statusMessage: AppStrings.ripStopped)
        }
    }

    private func logStatus() async -> String {
        await activeLog?.status ?? ""
    }

    private func markFailed(_ reason: String, logStatus: String) {
        state.markFailed(statusMessage: "\(reason) \(logStatus)")
    }

    private func savePreflightFailure(_ message: String) async {
        await activeLog?.appendLine(message)
        await activeLog?.appendOutcome(AppStrings.ripLogOutcomePreflightFailed)
        markFailed(message, logStatus: await logStatus())
    }
}
