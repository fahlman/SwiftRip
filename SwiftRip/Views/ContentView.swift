//
//  ContentView.swift
//  SwiftRip
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var viewModel = RipViewModel()
    @State private var alerts = MainWindowAlerts(interruptionCoordinator: .shared)
    @State private var isDVDPickerPresented = false
    @State private var isOutputDirectoryPickerPresented = false
    @State private var outputDirectoryPickerPurpose: OutputDirectoryPickerPurpose?
    @State private var outputDirectoryPickerMessage: String?
    @State private var hasPresentedUsageNotice = false
    @State private var hasPresentedInitialOutputDirectoryPrompt = false
    @State private var hasRunLaunchAutomation = false

    private static let chooseDVDTitle = AppStrings.chooseDVDTitle

    var body: some View {
        DVDStatusView(
            hasSelectedDVD: viewModel.hasSelectedDVD,
            isEncoding: viewModel.isEncoding,
            progress: viewModel.progress,
            remainingTimeText: remainingTimeText,
            displayName: viewModel.dvdDisplayName,
            accessibilityValue: dvdStatusAccessibilityValue
        )
        .padding()
        .frame(
            maxWidth: .infinity,
            maxHeight: .infinity
        )
        .fileImporter(
            isPresented: $isDVDPickerPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleDVDPickerResult(result)
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: "/Volumes", isDirectory: true))
        .fileDialogConfirmationLabel(Self.chooseDVDTitle)
        .fileImporter(
            isPresented: $isOutputDirectoryPickerPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleOutputDirectoryPickerResult(result)
        }
        .fileDialogDefaultDirectory(viewModel.defaultOutputDirectory)
        .fileDialogConfirmationLabel(AppStrings.chooseOutputFolderPrompt)
        .fileDialogMessage(outputDirectoryPickerMessage.map(Text.init))
        .onDisappear {
            Task {
                await viewModel.stopRipForWindowCloseOrAppQuit()
            }
        }
        .onAppear {
            viewModel.refreshDVDs()
            alerts.interruptionCoordinator.isRipActive = { [weak viewModel = viewModel] in
                viewModel?.isEncoding ?? false
            }
            Task { @MainActor in
                await Task.yield()
                continueLaunchAutomationIfAllowed()
            }
        }
        .onChange(of: viewModel.isEncoding) { _, isEncoding in
            if !isEncoding {
                alerts.interruptionCoordinator.clearPendingRequest()
            }
        }
        .modifier(MainWindowAlertsModifier(
            alerts: alerts,
            stopRip: { await viewModel.stopRipForWindowCloseOrAppQuit() },
            acknowledgeUsageNotice: acknowledgeUsageNotice
        ))
        .toolbar {
            RipToolbar(actions: ripCommandActions)
        }
        .focusedSceneValue(\.ripCommandActions, ripCommandActions)
    }

    private var ripCommandActions: RipCommandActions {
        RipCommandActions(
            availability: viewModel.commandAvailability,
            chooseDVD: chooseDVD,
            rip: startRip,
            stop: stopRip,
            eject: ejectDVD,
            revealOutput: revealOutput,
            revealLog: revealLog
        )
    }

    private func chooseDVD() {
        guard viewModel.commandAvailability.canChooseDVD else { return }

        isDVDPickerPresented = true
    }

    private func handleDVDPickerResult(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        guard viewModel.commandAvailability.canChooseDVD else { return }

        chooseDVD(at: url)
    }

    private var dvdStatusAccessibilityValue: String {
        if viewModel.isEncoding, let selectedDVDName = viewModel.selectedDVDName {
            return ([
                AppStrings.ripping(selectedDVDName),
                AppStrings.percentComplete(progressPercent),
                remainingTimeText
            ] as [String?])
                .compactMap(\.self)
                .joined(separator: " ")
        }

        return viewModel.dvdDisplayName
    }

    private var progressPercent: Int {
        Int(min(max(viewModel.progress, 0), 1) * 100)
    }

    private var remainingTimeText: String? {
        guard viewModel.isEncoding, let estimatedRemainingTime = viewModel.estimatedRemainingTime else { return nil }

        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        let now = Date()
        return formatter.localizedString(
            for: Date(timeInterval: max(estimatedRemainingTime, 0), since: now),
            relativeTo: now
        )
    }

    private func startRip() {
        guard viewModel.commandAvailability.canRip else { return }
        guard !viewModel.needsOutputDirectoryPermission else {
            presentOutputDirectoryPicker(
                purpose: .startRip,
                message: AppStrings.outputFolderPermissionMessage
            )
            return
        }

        startRipAfterOutputPermission()
    }

    private func startRipAfterOutputPermission() {
        Task {
            let result = await viewModel.startRip { outputURL in
                NSWorkspace.shared.activateFileViewerSelecting([outputURL])
            }

            switch result {
            case .ignored, .ended:
                break
            case .failed(let message):
                await alerts.showRipFailure(message) { viewModel.failureMessage == message }
            }
        }
    }

    private func continueLaunchAutomationIfAllowed() {
        guard presentUsageNoticeIfNeeded() else { return }
        presentInitialOutputDirectoryPromptIfNeeded()
        runLaunchAutomationIfNeeded()
    }

    private func presentUsageNoticeIfNeeded() -> Bool {
        guard !hasPresentedUsageNotice else { return true }
        guard !FirstRunUsageNoticePrompter.isSuppressed() else { return true }
        guard !viewModel.hasAcknowledgedCurrentUsageNotice else { return true }

        hasPresentedUsageNotice = true
        alerts.current = .usageNotice
        return false
    }

    private func acknowledgeUsageNotice() {
        viewModel.acknowledgeCurrentUsageNotice()
        continueLaunchAutomationIfAllowed()
    }

    private func presentInitialOutputDirectoryPromptIfNeeded() {
        guard !hasPresentedInitialOutputDirectoryPrompt else { return }
        guard !FirstRunOutputPermissionPrompter.isSuppressed() else { return }
        guard FirstRunOutputPermissionPrompter.isForced() || viewModel.needsOutputDirectoryPermission else { return }

        hasPresentedInitialOutputDirectoryPrompt = true
        presentOutputDirectoryPicker(
            purpose: .firstRun,
            message: AppStrings.firstRunOutputFolderMessage
        )
    }

    private func runLaunchAutomationIfNeeded() {
        guard !hasRunLaunchAutomation else { return }
        hasRunLaunchAutomation = true

        guard let invalidDVDPath = AppLaunchConfiguration.value(for: "SWIFTRIP_UI_TEST_INVALID_DVD_PATH") else {
            return
        }

        chooseDVD(at: URL(fileURLWithPath: invalidDVDPath, isDirectory: true))
    }

    private func chooseDVD(at url: URL) {
        if !viewModel.chooseDVD(at: url) {
            alerts.current = .warning(
                title: AppStrings.invalidDVDSelectionTitle,
                message: AppStrings.chooseVideoTSFolder(directoryName: DVDVolume.videoTSDirectoryName)
            )
        }
    }

    private func presentOutputDirectoryPicker(
        purpose: OutputDirectoryPickerPurpose,
        message: String
    ) {
        outputDirectoryPickerPurpose = purpose
        outputDirectoryPickerMessage = message
        isOutputDirectoryPickerPresented = true
    }

    private func handleOutputDirectoryPickerResult(_ result: Result<[URL], Error>) {
        let purpose = outputDirectoryPickerPurpose
        outputDirectoryPickerPurpose = nil
        outputDirectoryPickerMessage = nil

        guard case .success(let urls) = result, let url = urls.first else { return }

        setOutputDirectory(url, purpose: purpose)
    }

    private func setOutputDirectory(_ url: URL, purpose: OutputDirectoryPickerPurpose?) {
        do {
            try viewModel.setOutputDirectory(url)
        } catch {
            alerts.current = .warning(
                title: AppStrings.outputFolderPermissionFailedTitle,
                message: error.localizedDescription
            )
            return
        }

        if purpose == .startRip {
            startRipAfterOutputPermission()
        }
    }

    private func stopRip() {
        guard viewModel.commandAvailability.canStop else { return }

        viewModel.cancelRip()
    }

    private func ejectDVD() {
        guard viewModel.commandAvailability.canEject else { return }

        viewModel.ejectCompletedDVD()
    }

    private func revealOutput() {
        guard let movieURL = viewModel.movieURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([movieURL])
    }

    private func revealLog() {
        guard let logFileURL = viewModel.logFileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([logFileURL])
    }

}

private enum FirstRunUsageNoticePrompter {
    static func isSuppressed(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> Bool {
        if AppLaunchConfiguration.isRunningUnderXCTest(environment: environment, arguments: arguments) {
            return true
        }

        return AppLaunchConfiguration.isEnabled(
            "SWIFTRIP_SUPPRESS_USAGE_NOTICE",
            environment: environment,
            arguments: arguments
        )
    }
}

#Preview {
    ContentView()
}

private enum OutputDirectoryPickerPurpose {
    case firstRun
    case startRip
}
