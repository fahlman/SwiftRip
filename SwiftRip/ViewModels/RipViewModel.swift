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
    /// The rip finished, but the user should be told that the movie isn't whole.
    case endedWithMissingParts(message: String)
    /// The rip couldn't start or failed, and the user should be told why.
    case failed(message: String)
    /// The rip finished, but its disc couldn't be ejected, and the user should be
    /// told why.
    case notEjected(message: String)
}

enum DVDSelectionResult: Equatable {
    case selected
    case notADVD
    /// The disc is in use, or this one was overtaken by another choice or removed.
    case ignored
}

/// A disc that's being looked at. The same one can be chosen twice.
private struct PendingDVDSelection {
    let id = UUID()
    let dvd: DVDVolume
}

/// Runs rips and holds what the main window shows. The window reads `state`'s
/// properties from here directly.
@MainActor
@Observable
@dynamicMemberLookup
final class RipViewModel {
    private var state = RipLifecycleState()

    private let environment: RipEnvironment
    private let outputFilenameFormatter: OutputFilenameFormatter
    private let ripEngine: RipEngine

    @ObservationIgnored
    private var ripTask: Task<RipStartResult, Never>?
    @ObservationIgnored
    private var activeStopRequest: RipStopRequest?
    @ObservationIgnored
    private var isClosingOrQuitting = false
    /// Nil as soon as something overtakes it, so a late answer is dropped.
    @ObservationIgnored
    private var pendingDVDSelection: PendingDVDSelection?
    @ObservationIgnored
    private var selectedDVDInputAccess: (any SecurityScopedResourceAccess)?
    @ObservationIgnored
    private var activeLog: RipLog?
    @ObservationIgnored
    private var encodingStartedAt: Date?

    init(environment: RipEnvironment = .production) {
        self.environment = environment
        self.outputFilenameFormatter = OutputFilenameFormatter(dateProvider: environment.dateProvider)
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

    /// The last disc stays selected until this one has been looked at, which can take
    /// a while. If the user goes on without it, by choosing another or using the last
    /// one, or takes it out, this one is dropped.
    func chooseDVD(at url: URL) async -> DVDSelectionResult {
        guard !state.isUsingDVD else { return .ignored }

        let dvd = DVDVolume(url: url)
        let selection = PendingDVDSelection(dvd: dvd)
        pendingDVDSelection = selection
        let access = environment.dvdInputAccessProvider.startAccessing(url)
        let isAvailable = await ripEngine.isAvailable(dvd)

        guard selection.id == pendingDVDSelection?.id, !state.isUsingDVD else {
            access.stopAccessing()
            return .ignored
        }
        pendingDVDSelection = nil
        guard isAvailable else {
            access.stopAccessing()
            clearDVDSelection()
            return .notADVD
        }

        replaceDVDInputAccess(with: access)
        selectDVD(dvd)
        return .selected
    }

    /// A disc that was ejected in Finder or unplugged can't be ripped. Once HandBrake is
    /// running, it finds out by itself, so the disc is let go when it has ended.
    func volumeDidUnmount(at volumeURL: URL) {
        if pendingDVDSelection?.dvd.isOnVolume(at: volumeURL) == true {
            pendingDVDSelection = nil
        }
        guard state.selectedDVD?.isOnVolume(at: volumeURL) == true else { return }

        activeStopRequest?.discDidGoAway()
        state.removeDVD()
        clearAccessToRemovedDVD()
    }

    func findOutputDirectory() async {
        await environment.appSettings.findOutputDirectory()
    }

    func setOutputDirectory(_ url: URL) throws {
        try environment.appSettings.setOutputDirectory(url)
    }

    func acknowledgeCurrentUsageNotice() {
        environment.appSettings.acknowledgeCurrentUsageNotice()
    }

    func selectDVD(_ dvd: DVDVolume) {
        guard !state.isUsingDVD else { return }

        state.selectDVD(dvd)
    }

    /// Runs a rip to its end. Only the caller whose request started it hears how
    /// it went.
    @discardableResult
    func startRip(revealOutput: @escaping @MainActor @Sendable (URL) -> Void) async -> RipStartResult {
        guard !state.isUsingDVD, ripTask == nil else { return .ignored }

        pendingDVDSelection = nil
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
        clearAccessToRemovedDVD()
        return isAnyoneLeftToTell ? result : .ended
    }

    /// Asks the active rip to stop. It stays active, holding its disc and output
    /// folder, until HandBrake has exited and the incomplete file is deleted.
    func cancelRip() {
        guard let activeStopRequest else { return }

        state.beginStopping()
        activeStopRequest.request()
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

    /// Ejects the last finished rip's disc. If that fails, `ejectFailureMessage` says why.
    func ejectCompletedDVD() async {
        guard state.canEjectCompletedDVD, let selectedDVD = state.selectedDVD else { return }

        pendingDVDSelection = nil
        state.beginEjecting()
        do {
            try await environment.dvdDeviceEjector.ejectDVD(at: selectedDVD.url)
        } catch CocoaError.fileManagerUnmountBusy {
            // macOS's own text for this says only that the disk couldn't be ejected.
            state.markEjectFailed(message: AppStrings.ejectFailedDVDInUse)
            return
        } catch {
            state.markEjectFailed(message: error.localizedDescription)
            clearAccessToRemovedDVD()
            return
        }

        clearDVDSelection()
    }

    private func clearDVDSelection() {
        clearDVDInputAccess()
        state.clearDVDSelection()
    }

    /// A disc that goes away while it's in use is only let go as that ends.
    private func clearAccessToRemovedDVD() {
        guard !state.hasSelectedDVD else { return }
        clearDVDInputAccess()
    }

    private func replaceDVDInputAccess(with access: any SecurityScopedResourceAccess) {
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

        // Opening the folder can take a while, so the rip is under way from here. It uses
        // the settings as they are now. Changes made meanwhile are for the next one.
        let outputName = outputFilenameFormatter.outputName(
            for: selectedDVD.name,
            format: environment.appSettings.outputFilenameFormat
        )
        let stateBefore = state
        state.beginPreflight()

        // Only a folder that actually opened will do. The one shown, or Movies,
        // could be somewhere the user didn't choose.
        guard let directoryAccess = await environment.appSettings.startAccessingOutputDirectory() else {
            state.undoPreflight(restoring: stateBefore)
            return stopRequest.isRequested ? .ended : .needsOutputDirectory
        }
        defer {
            directoryAccess.stopAccessing()
            activeLog = nil
        }

        let plan = await ripEngine.makePlan(
            for: selectedDVD,
            outputURL: directoryAccess.url.appendingPathComponent(outputName)
        )
        await beginLog(for: plan)

        var result = RipStartResult.ended
        for await event in ripEngine.events(for: plan, stopRequest: stopRequest) {
            await handleRipEngineEvent(event, of: plan, revealOutput: revealOutput)

            // Read as the rip ends, before the user can choose another disc.
            guard case .finished = event else { continue }
            if let message = state.failureMessage {
                result = .failed(message: message)
            } else if let message = state.ejectFailureMessage {
                result = .notEjected(message: message)
            } else if state.movieHasMissingParts, let movieURL = state.movieURL {
                let missingParts = AppStrings.missingParts(fileName: movieURL.lastPathComponent)
                let logStatus = await activeLog?.status ?? ""
                result = .endedWithMissingParts(message: "\(missingParts) \(logStatus)")
            }
        }
        return result
    }

    private func handleRipEngineEvent(
        _ event: RipEngineEvent,
        of plan: RipPlan,
        revealOutput: @escaping @MainActor @Sendable (URL) -> Void
    ) async {
        switch event {
        case .discFoundMissing:
            state.removeDVD()
        case .encodingStarted:
            await beginEncoding(plan.input)
        case .movieStarted(let movieURL):
            state.movieURL = movieURL
        case .toolOutput(let output):
            await activeLog?.append(output)
        case .progressUpdated(let progress):
            showProgress(progress)
        case .workingFolderKept(let message):
            await activeLog?.appendParagraph(message)
        case .finished(let result):
            await finishRip(result, of: plan, revealOutput: revealOutput)
        }
    }

    private func beginLog(for plan: RipPlan) async {
        let log = await RipLog(
            plan: plan,
            configuration: environment.configuration,
            directoryURL: environment.logDirectoryURL,
            now: environment.dateProvider
        )
        activeLog = log

        state.logFileURL = log.url

        await log.appendParagraph(AppStrings.ripLogSelectedDVD(plan.input.name))
        await log.appendLine(AppStrings.ripLogOutputFile(plan.outputURL.path))
    }

    private func beginEncoding(_ selectedDVD: DVDVolume) async {
        await activeLog?.appendParagraph(AppStrings.ripLogStartedRipping(selectedDVD.name))
        encodingStartedAt = environment.dateProvider()
        state.beginEncoding()
    }

    private func showProgress(_ progress: RipProgress) {
        let shown = RipProgress(
            value: progress.value,
            remainingTime: progress.remainingTime ?? estimatedRemainingTime(for: progress.value)
        ).asShown

        // Changing the state redraws the window, even if nothing in it is different.
        guard shown != state.progress else { return }
        state.updateProgress(shown)
    }

    private func estimatedRemainingTime(for progress: Double) -> TimeInterval? {
        guard progress > 0.01, progress < 1, let encodingStartedAt else { return nil }

        let elapsedTime = environment.dateProvider().timeIntervalSince(encodingStartedAt)
        guard elapsedTime >= 10 else { return nil }

        return elapsedTime * ((1 - progress) / progress)
    }

    private func finishRip(
        _ result: RipResult,
        of plan: RipPlan,
        revealOutput: @escaping @MainActor @Sendable (URL) -> Void
    ) async {
        switch result {
        case let .completed(exitCode, movieURL, hasMissingParts):
            await finishCompletedRip(
                exitCode: exitCode,
                movieURL: movieURL,
                hasMissingParts: hasMissingParts,
                revealOutput: revealOutput
            )
        case let .failed(exitCode, cause, placement):
            await finishFailedRip(exitCode: exitCode, cause: cause, placement: placement, requestedURL: plan.outputURL)
        case let .outputValidationFailed(exitCode, movieURL, message):
            state.movieURL = movieURL
            await activeLog?.appendParagraph(AppStrings.ripLogOutputValidationFailed())
            await activeLog?.appendLine(message)
            await activeLog?.appendOutcome(AppStrings.ripLogOutcomeFailed)
            await activeLog?.appendExitCode(exitCode)
            notifyRipFailed(message: message)
            await markFailed(message)
        case let .canceled(exitCode, cleanup):
            await finishCanceledRip(exitCode: exitCode, cleanup: cleanup)
        case .preflightFailed(let message):
            await activeLog?.appendLine(message)
            await activeLog?.appendOutcome(AppStrings.ripLogOutcomePreflightFailed)
            await markFailed(message)
        }
    }

    private func finishCompletedRip(
        exitCode: Int32,
        movieURL: URL,
        hasMissingParts: Bool,
        revealOutput: @MainActor @Sendable (URL) -> Void
    ) async {
        let missingParts = AppStrings.missingParts(fileName: movieURL.lastPathComponent)

        state.movieURL = movieURL
        await activeLog?.appendParagraph(
            hasMissingParts ? missingParts : AppStrings.ripLogRipCompletedSuccessfully()
        )
        await activeLog?.appendLine(AppStrings.ripLogCompletedOutputProtected(movieURL.path))
        notifyRipCompleted(outputURL: movieURL, hasMissingParts: hasMissingParts)
        await activeLog?.appendOutcome(
            hasMissingParts ? AppStrings.missingPartsTitle : AppStrings.ripLogOutcomeCompleted
        )
        await activeLog?.appendExitCode(exitCode)

        state.markCompleted(hasMissingParts: hasMissingParts)
        clearDVDInputAccess()
        if environment.appSettings.shouldRevealCompletedFile {
            revealOutput(movieURL)
        }
        // A disc that couldn't be read all the way isn't done with.
        if environment.appSettings.shouldAutoEjectAfterSuccessfulRip, !hasMissingParts {
            await ejectCompletedDVD()
        }
    }

    private func finishFailedRip(
        exitCode: Int32,
        cause: RipFailureCause,
        placement: RipPlacement,
        requestedURL: URL
    ) async {
        // Without a file, all there is to name is the one that was asked for.
        let outputURL = placement.movieURL ?? requestedURL
        var reason = cause.message

        state.movieURL = placement.movieURL
        if placement == .noMovie {
            await activeLog?.appendParagraph(AppStrings.outputFileMissing(outputURL.path))
        } else {
            await activeLog?.appendParagraph(AppStrings.ripLogRipFailedOutputPreserved())
            await activeLog?.appendLine(AppStrings.ripLogOutputPreserved(outputURL.path))
        }
        switch placement {
        case .moved(let movieURL):
            reason += " \(AppStrings.incompleteMovieKept(fileName: movieURL.lastPathComponent))"
        case .notMoved(_, let message):
            await activeLog?.appendLine(message)
            reason += " \(message)"
        case .noMovie:
            break
        }
        await activeLog?.appendOutcome(AppStrings.ripLogOutcomeFailed)
        await activeLog?.appendExitCode(exitCode)

        notifyRipFailed(message: cause.message)
        await markFailed(reason)
    }

    private func notifyRipCompleted(outputURL: URL, hasMissingParts: Bool) {
        environment.ripNotifier.notifyRipCompleted(
            outputURL: outputURL,
            hasMissingParts: hasMissingParts,
            sound: environment.appSettings.completionSound,
            isNotificationEnabled: environment.appSettings.isCompletionNotificationEnabled,
            logError: notificationErrorLogger()
        )
    }

    private func notifyRipFailed(message: String) {
        environment.ripNotifier.notifyRipFailed(
            message: message,
            isNotificationEnabled: environment.appSettings.isCompletionNotificationEnabled,
            logError: notificationErrorLogger()
        )
    }

    /// Holds on to this rip's log. An error can come once the rip has ended, or while
    /// another one runs.
    private func notificationErrorLogger() -> @Sendable (String) async -> Void {
        { [activeLog] message in
            await activeLog?.appendParagraph(message)
        }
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
            await markFailed("\(AppStrings.ripStopped) \(cleanupFailure)")
        } else {
            state.markCanceled()
        }
    }

    private func markFailed(_ reason: String) async {
        let logStatus = await activeLog?.status ?? ""
        state.markFailed(message: "\(reason) \(logStatus)")
    }
}
