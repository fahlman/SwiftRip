//
//  SettingsView.swift
//  SwiftRip
//

import Foundation
import Sparkle
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Bindable var updater: AppUpdater
    @State private var settings = AppSettings.shared
    @State private var outputDirectoryErrorMessage: String?
    @State private var isOutputDirectoryPickerPresented = false

    var body: some View {
        TabView {
            Tab(AppStrings.settingsFilesTitle, systemImage: SwiftRipSymbols.folder) {
                filesPage
            }

            Tab(AppStrings.settingsCompletionTitle, systemImage: SwiftRipSymbols.completion) {
                completionPage
            }

            Tab(AppStrings.settingsUpdatesTitle, systemImage: SwiftRipSymbols.updates) {
                UpdatesPage(checksAutomatically: $updater.checksAutomatically)
            }
        }
    }

    private var filesPage: some View {
        Form {
            outputLocationRow
            outputLocationControls
            filenameFormatRow

            if let outputDirectoryErrorMessage {
                Text(outputDirectoryErrorMessage)
                    .foregroundStyle(SwiftRipColors.errorText)
                    .accessibilityIdentifier("outputDirectoryErrorMessage")
            }
        }
        .settingsPage()
        .fileImporter(
            isPresented: $isOutputDirectoryPickerPresented,
            allowedContentTypes: [.folder],
            allowsMultipleSelection: false
        ) { result in
            handleOutputDirectoryPickerResult(result)
        }
        .fileDialogDefaultDirectory(settings.outputDirectoryURL)
        .fileDialogConfirmationLabel(AppStrings.settingsChangePrompt)
    }

    private var completionPage: some View {
        Form {
            completionSoundRow

            Toggle(AppStrings.settingsNotificationTitle, isOn: $settings.isCompletionNotificationEnabled)
                .accessibilityIdentifier("completionNotificationToggle")

            Toggle(AppStrings.settingsRevealCompletedFileTitle, isOn: $settings.shouldRevealCompletedFile)
                .accessibilityIdentifier("revealCompletedFileToggle")

            Toggle(AppStrings.settingsAutoEjectTitle, isOn: $settings.shouldAutoEjectAfterSuccessfulRip)
                .accessibilityIdentifier("autoEjectToggle")
        }
        .settingsPage()
    }

    private var outputLocationRow: some View {
        LabeledContent(AppStrings.settingsOutputLocationTitle) {
            OutputDirectoryLocationView(url: settings.outputDirectoryURL)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(AppStrings.settingsOutputLocationTitle)
                .accessibilityValue(settings.outputDirectoryURL.path(percentEncoded: false))
                .accessibilityIdentifier("outputDirectoryPathControl")
        }
    }

    private var outputLocationControls: some View {
        HStack {
            Spacer()

            Button {
                isOutputDirectoryPickerPresented = true
            } label: {
                Text(AppStrings.settingsChangeTitle)
                    .accessibilityIdentifier("changeOutputDirectoryButton")
            }
            .buttonStyle(.bordered)

            Button {
                settings.resetOutputDirectoryToMovies()
                outputDirectoryErrorMessage = nil
            } label: {
                Text(AppStrings.settingsResetTitle)
                    .accessibilityIdentifier("resetOutputDirectoryButton")
            }
            .buttonStyle(.bordered)
            .disabled(!settings.hasChosenOutputDirectory)
        }
    }

    private var filenameFormatRow: some View {
        Picker(AppStrings.settingsFilenameFormatTitle, selection: $settings.outputFilenameFormat) {
            ForEach(OutputFilenameFormat.allCases) { format in
                Text(format.title)
                    .tag(format)
            }
        }
        .accessibilityLabel(AppStrings.settingsFilenameFormatTitle)
        .accessibilityIdentifier("filenameFormatPicker")
    }

    private var completionSoundRow: some View {
        Picker(AppStrings.settingsCompletionSoundTitle, selection: $settings.completionSound) {
            ForEach(CompletionSound.allCases) { sound in
                Text(sound.title)
                    .tag(sound)
            }
        }
        .accessibilityLabel(AppStrings.settingsCompletionSoundTitle)
        .accessibilityIdentifier("completionSoundPicker")
    }

    private func handleOutputDirectoryPickerResult(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }

        do {
            try settings.setOutputDirectory(url)
            outputDirectoryErrorMessage = nil
        } catch {
            outputDirectoryErrorMessage = error.localizedDescription
        }
    }
}

#Preview {
    // Never started, so it looks for nothing.
    SettingsView(updater: AppUpdater(SPUStandardUpdaterController(
        startingUpdater: false,
        updaterDelegate: nil,
        userDriverDelegate: nil
    ).updater))
}

private struct OutputDirectoryLocationView: View {
    let url: URL

    var body: some View {
        Text(fullPath)
            .lineLimit(1)
            .truncationMode(.middle)
            .foregroundStyle(.secondary)
            .help(fullPath)
    }

    private var fullPath: String {
        url.path(percentEncoded: false)
    }
}
