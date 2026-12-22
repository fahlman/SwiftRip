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
            alerts.interruptionCoordinator.isRipActive = { [weak viewModel = viewModel] in
                viewModel?.isEncoding ?? false
            }
            Task { @MainActor in
                await Task.yield()
                await presentFirstRunPromptsIfNeeded()
            }
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { notification in
            guard let volumeURL = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            viewModel.volumeDidUnmount(at: volumeURL)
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
                AppStrings.percentComplete(viewModel.progress.percent),
                remainingTimeText
            ] as [String?])
                .compactMap(\.self)
                .joined(separator: " ")
        }

        return viewModel.dvdDisplayName
    }

    private var remainingTimeText: String? {
        guard viewModel.isEncoding, let remainingTime = viewModel.progress.remainingTime else { return nil }

        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        let now = Date()
        return formatter.localizedString(
            for: Date(timeInterval: remainingTime, since: now),
            relativeTo: now
        )
    }

    private func startRip() {
        guard viewModel.commandAvailability.canRip else { return }

        Task {
            let result = await viewModel.startRip { outputURL in
                NSWorkspace.shared.activateFileViewerSelecting([outputURL])
            }

            switch result {
            case .ignored, .ended:
                break
            case .needsOutputDirectory:
                // This asks for the folder, so the look from when the window opened mustn't ask too.
                hasPresentedInitialOutputDirectoryPrompt = true
                await alerts.ripDidEnd()
                guard viewModel.commandAvailability.canRip else { return }
                presentOutputDirectoryPicker(
                    purpose: .startRip,
                    message: AppStrings.outputFolderPermissionMessage
                )
            case .failed(let message):
                await alerts.showFailure(title: AppStrings.ripFailedTitle, message: message) {
                    viewModel.failureMessage == message
                }
            case .notEjected(let message):
                await showEjectFailure(message)
            }
        }
    }

    private func showEjectFailure(_ message: String) async {
        await alerts.showFailure(title: AppStrings.ejectFailedTitle, message: message) {
            viewModel.ejectFailureMessage == message
        }
    }

    private func presentFirstRunPromptsIfNeeded() async {
        guard presentUsageNoticeIfNeeded() else { return }
        await presentInitialOutputDirectoryPromptIfNeeded()
    }

    private func presentUsageNoticeIfNeeded() -> Bool {
        guard !hasPresentedUsageNotice else { return true }
        guard !LaunchSwitches.current.hidesUsageNotice else { return true }
        guard !viewModel.hasAcknowledgedCurrentUsageNotice else { return true }

        hasPresentedUsageNotice = true
        alerts.current = .usageNotice
        return false
    }

    private func acknowledgeUsageNotice() {
        viewModel.acknowledgeCurrentUsageNotice()
        Task {
            await presentFirstRunPromptsIfNeeded()
        }
    }

    private func presentInitialOutputDirectoryPromptIfNeeded() async {
        await viewModel.findOutputDirectory()

        // The user may have gone on while a slow drive was looked for. A rip asks for
        // a folder if it needs one.
        guard !viewModel.isEncoding else { return }
        guard !isDVDPickerPresented, !isOutputDirectoryPickerPresented, alerts.current?.kind != .warning else { return }
        guard !hasPresentedInitialOutputDirectoryPrompt else { return }
        let switches = LaunchSwitches.current
        guard !switches.hidesOutputFolderPrompt else { return }
        guard switches.forcesOutputFolderPrompt || viewModel.needsOutputDirectoryPermission else { return }

        hasPresentedInitialOutputDirectoryPrompt = true
        presentOutputDirectoryPicker(
            purpose: .firstRun,
            message: AppStrings.firstRunOutputFolderMessage
        )
    }

    private func chooseDVD(at url: URL) {
        Task {
            guard await viewModel.chooseDVD(at: url) == .notADVD else { return }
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
            startRip()
        }
    }

    private func stopRip() {
        guard viewModel.commandAvailability.canStop else { return }

        viewModel.cancelRip()
    }

    private func ejectDVD() {
        guard viewModel.commandAvailability.canEject else { return }

        Task {
            await viewModel.ejectCompletedDVD()
            if let message = viewModel.ejectFailureMessage {
                await showEjectFailure(message)
            }
        }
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

#Preview {
    ContentView()
}

private enum OutputDirectoryPickerPurpose {
    case firstRun
    case startRip
}
