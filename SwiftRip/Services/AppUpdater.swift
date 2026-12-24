//
//  AppUpdater.swift
//  SwiftRip
//

import Foundation
import Observation
import Sparkle

/// What SwiftRip shows of Sparkle, which looks for new versions and installs them in
/// windows of its own. Sparkle keeps both of these values. SwiftRip only reads them, and
/// passes on what Sparkle says about their changes.
@Observable
final class AppUpdater {
    @ObservationIgnored private let updater: SPUUpdater
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    init(_ updater: SPUUpdater) {
        self.updater = updater
        // Sparkle passes on a change made to its saved choice outside the app, and doesn't
        // say on which thread.
        observations = [
            updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.withMutation(keyPath: \.canCheckForUpdates) {} }
            },
            updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in
                Task { @MainActor [weak self] in self?.withMutation(keyPath: \.checksAutomatically) {} }
            }
        ]
    }

    /// False until Sparkle has started, and while it's busy with an update.
    var canCheckForUpdates: Bool {
        access(keyPath: \.canCheckForUpdates)
        return updater.canCheckForUpdates
    }

    /// Setting it counts as the user's answer to Sparkle's own question, so Sparkle won't
    /// ask any more. Reading it doesn't.
    var checksAutomatically: Bool {
        get {
            access(keyPath: \.checksAutomatically)
            return updater.automaticallyChecksForUpdates
        }
        set {
            updater.automaticallyChecksForUpdates = newValue
        }
    }

    func checkForUpdates() {
        updater.checkForUpdates()
    }
}
