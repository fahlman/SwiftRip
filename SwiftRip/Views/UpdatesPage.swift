//
//  UpdatesPage.swift
//  SwiftRip
//

import SwiftUI

/// The Updates page in Settings, the same in every app that uses Sparkle. How it looks and
/// reads is in the shared rules, so it changes only when they do.
struct UpdatesPage: View {
    /// Sparkle's own saved choice. Setting it answers Sparkle's question.
    @Binding var checksAutomatically: Bool

    var body: some View {
        Form {
            Toggle(isOn: $checksAutomatically) {
                Text(AppStrings.settingsAutomaticUpdateChecksTitle)
                Text(AppStrings.settingsAutomaticUpdateChecksDetail)
            }
            .accessibilityIdentifier("automaticUpdateChecksToggle")
        }
        .settingsPage()
    }
}

extension View {
    /// A page in Settings. Each is as tall as what's on it. All are as wide as the shared
    /// Updates page, so the window keeps its width from tab to tab.
    func settingsPage() -> some View {
        formStyle(.grouped)
            .scrollDisabled(true)
            .frame(width: SwiftRipLayout.settingsPageWidth)
            .fixedSize(horizontal: false, vertical: true)
    }
}
