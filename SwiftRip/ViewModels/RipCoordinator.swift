//
//  RipCoordinator.swift
//  SwiftRip
//

import Foundation

@MainActor
struct RipEnvironment {
    let configuration: RipConfiguration
    let fileManager: FileManager
    let handBrakeRunner: HandBrakeRunning
    let dvdInputAccessProvider: any DVDInputAccessProviding
    let appSettings: AppSettings
    let ripNotifier: RipNotifying
    let dvdDeviceEjector: DVDDeviceEjecting
    let logDirectoryOverride: URL?
    let dateProvider: @Sendable () -> Date

    static var production: RipEnvironment {
        RipEnvironment(
            configuration: .production,
            fileManager: .default,
            handBrakeRunner: ProcessHandBrakeRunner(),
            dvdInputAccessProvider: SecurityScopedDVDInputAccessProvider(),
            appSettings: .shared,
            ripNotifier: SystemRipNotifier(),
            dvdDeviceEjector: WorkspaceDVDDeviceEjector()
        )
    }

    init(
        configuration: RipConfiguration,
        fileManager: FileManager,
        handBrakeRunner: HandBrakeRunning,
        dvdInputAccessProvider: any DVDInputAccessProviding = SecurityScopedDVDInputAccessProvider(),
        appSettings: AppSettings,
        ripNotifier: RipNotifying = SystemRipNotifier(),
        dvdDeviceEjector: DVDDeviceEjecting = WorkspaceDVDDeviceEjector(),
        logDirectoryOverride: URL? = nil,
        dateProvider: @escaping @Sendable () -> Date = Date.init
    ) {
        self.configuration = configuration
        self.fileManager = fileManager
        self.handBrakeRunner = handBrakeRunner
        self.dvdInputAccessProvider = dvdInputAccessProvider
        self.appSettings = appSettings
        self.ripNotifier = ripNotifier
        self.dvdDeviceEjector = dvdDeviceEjector
        self.logDirectoryOverride = logDirectoryOverride
        self.dateProvider = dateProvider
    }
}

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

@MainActor
final class RipCoordinator {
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

    var onStateChange: (@MainActor (RipLifecycleState) -> Void)?

    private var state = RipLifecycleState()
    private let outputFilenameFormatter: OutputFilenameFormatter
    private let outputURLResolver: OutputURLResolver
    private let ripEngine: RipEngine
    private let environment: RipEnvironment

    private var ripTask: Task<RipStartResult, Never>?
    private var activeStopRequest: RipStopRequest?
    private var isClosingOrQuitting = false
    private var selectedDVDInputAccess: (any DVDInputAccess)?
    private var activeOutputDirectoryAccess: (any SecurityScopedResourceAccess)?
    private var activeLog: RipLog?
    private var encodingStartedAt: Date?
    /// An output file asked for by name. Without one, each rip takes its folder
    /// and filename from the settings in force when it starts.
    private var requestedOutputURL: URL?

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

    var stateSnapshot: RipLifecycleState {
        state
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

    var defaultLogDirectory: URL {
        if let logDirectoryOverride = environment.logDirectoryOverride {
            return logDirectoryOverride
        }

        let libraryURL = environment.fileManager.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? environment.fileManager.homeDirectoryForCurrentUser.appendingPathComponent("Library", isDirectory: true)

        return libraryURL
            .appendingPathComponent("Logs", isDirectory: true)
            .appendingPathComponent("SwiftRip", isDirectory: true)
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
        let dvd = DVDVolume(url: url)
        selectDVD(dvd, statusMessage: AppStrings.readyToRip(url.lastPathComponent))
        return true
    }

    func setOutputURL(_ url: URL) {
        let outputURL = outputURLResolver.normalizedMovieURL(for: url)
        requestedOutputURL = outputURL
        updateState { $0.apply(.setOutputURL(outputURL)) }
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

    func selectDVD(_ dvd: DVDVolume, outputURL: URL? = nil, statusMessage: String? = nil) {
        guard !state.isEncoding else { return }

        requestedOutputURL = outputURL
        let resolvedOutputURL = availableOutputURL(for: dvd, in: defaultOutputDirectory)
        let resolvedStatusMessage = statusMessage ?? AppStrings.readyToRip(dvd.name)
        updateState {
            $0.apply(.selectDVD(dvd: dvd, outputURL: resolvedOutputURL, statusMessage: resolvedStatusMessage))
        }
    }

    /// Runs a rip to its end. Only the caller whose request started it hears how
    /// it went.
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
            updateState { $0.apply(.setStatusMessage(error.localizedDescription)) }
            return
        }

        clearDVDInputAccess()
        updateState { $0.apply(.resetAfterEject) }
    }

    private func updateState(_ update: (inout RipLifecycleState) -> Void) {
        var updatedState = state
        update(&updatedState)
        state = updatedState
        onStateChange?(updatedState)
    }

    /// The output file a rip of `dvd` would create now, numbered if that name is
    /// taken. A file asked for by name goes where it says, not in `directory`.
    private func availableOutputURL(for dvd: DVDVolume, in directory: URL) -> URL {
        outputURLResolver.availableURL(
            for: requestedOutputURL ?? directory.appendingPathComponent(suggestedOutputName(for: dvd))
        )
    }

    private func suggestedOutputName(for dvd: DVDVolume) -> String {
        outputFilenameFormatter.outputName(
            for: dvd.name,
            format: environment.appSettings.outputFilenameFormat
        )
    }

    private func clearDVDSelection() {
        clearDVDSelection(statusMessage: AppStrings.initialStatusMessage)
    }

    private func clearDVDSelection(statusMessage: String) {
        clearDVDInputAccess()
        updateState { $0.apply(.clearDVDSelection(statusMessage: statusMessage)) }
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

        activeOutputDirectoryAccess = environment.appSettings.startAccessingOutputDirectory()
        defer {
            activeOutputDirectoryAccess?.stopAccessing()
            activeOutputDirectoryAccess = nil
            activeLog = nil
        }

        // Only a folder that actually opened will do. The one shown, or Movies,
        // could be somewhere the user didn't choose.
        guard let directory = activeOutputDirectoryAccess?.url ?? requestedOutputURL?.deletingLastPathComponent() else {
            return .needsOutputDirectory
        }

        let outputURL = availableOutputURL(for: selectedDVD, in: directory)
        updateState { $0.apply(.beginPreflight(outputURL: outputURL)) }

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
            updateState { $0.mutateActiveRip { $0.movieURL = movieURL } }
        case .toolOutput(let output):
            await activeLog?.append(output.text)
        case .progressUpdated(let progress):
            updateState {
                $0.apply(.updateProgress(
                    value: progress.value,
                    remainingTime: progress.remainingTime ?? estimatedRemainingTime(for: progress.value)
                ))
            }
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
            directoryURL: defaultLogDirectory,
            now: environment.dateProvider
        )
        activeLog = log

        let request = plan.request
        let session = RipSession(input: request.input, outputURL: request.outputURL, logFileURL: log.url)
        updateState { $0.apply(.prepareRipSession(session, statusMessage: AppStrings.readyToRip(request.input.name))) }

        await log.appendParagraph(AppStrings.ripLogSelectedDVD(request.input.name))
        await log.appendLine(AppStrings.ripLogOutputFile(request.outputURL.path))
    }

    private func beginEncoding(_ selectedDVD: DVDVolume) async {
        await activeLog?.appendParagraph(AppStrings.ripLogStartedRipping(selectedDVD.name))
        encodingStartedAt = environment.dateProvider()
        updateState { $0.apply(.beginEncoding(statusMessage: AppStrings.ripping(selectedDVD.name))) }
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
        guard let activeRip = state.activeRip else { return }

        // Without a file, all there is to name is the one that was asked for.
        let outputURL = movieURL ?? activeRip.outputURL
        updateState { $0.mutateActiveRip { $0.movieURL = movieURL } }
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
            encodingStartedAt = nil
            updateState { $0.apply(.markCompleted(statusMessage: statusMessage)) }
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
            encodingStartedAt = nil
            markFailed(statusMessage, logStatus: logStatus)
        case .outputValidationFailed(let message):
            notifyRipFailed(outputURL: outputURL, message: message)
            encodingStartedAt = nil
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
            updateState { $0.mutateActiveRip { $0.movieURL = nil } }
        case .deletedMovie(let movieURL):
            updateState { $0.mutateActiveRip { $0.movieURL = nil } }
            await activeLog?.appendParagraph(AppStrings.ripLogDeletedIncompleteOutputFile(movieURL.path))
        case let .notDeleted(movieURL, message):
            updateState { $0.mutateActiveRip { $0.movieURL = movieURL } }
            await activeLog?.appendParagraph(message)
            cleanupFailure = message
        }

        await activeLog?.appendParagraph(AppStrings.ripLogRipStoppedByUser)
        await activeLog?.appendOutcome(AppStrings.ripLogOutcomeCanceled)
        encodingStartedAt = nil
        if let cleanupFailure {
            // Stopping normally says nothing, but here a file is left that the user
            // should know about.
            markFailed("\(AppStrings.ripStopped) \(cleanupFailure)", logStatus: await logStatus())
        } else {
            updateState { $0.apply(.markCanceled(statusMessage: AppStrings.ripStopped)) }
        }
    }

    private func logStatus() async -> String {
        await activeLog?.status ?? ""
    }

    private func markFailed(_ reason: String, logStatus: String) {
        updateState { $0.apply(.markFailed(statusMessage: "\(reason) \(logStatus)")) }
    }

    private func savePreflightFailure(_ message: String) async {
        await activeLog?.appendLine(message)
        await activeLog?.appendOutcome(AppStrings.ripLogOutcomePreflightFailed)
        markFailed(message, logStatus: await logStatus())
    }
}
