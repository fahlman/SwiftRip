//
//  RipNotifierFakes.swift
//  SwiftRipTests
//

import Foundation
@testable import SwiftRip

extension RipTestSupport {
    struct NoOpRipNotifier: RipNotifying {
        func notifyRipCompleted(
            outputURL: URL,
            sound: CompletionSound,
            isNotificationEnabled: Bool,
            logError: @escaping @Sendable (String) async -> Void
        ) {}

        func notifyRipFailed(
            message: String,
            isNotificationEnabled: Bool,
            logError: @escaping @Sendable (String) async -> Void
        ) {}
    }

    @MainActor
    final class RecordingRipNotifier: RipNotifying {
        private(set) var completedOutputURLs: [URL] = []
        private(set) var completionSounds: [CompletionSound] = []
        private(set) var notificationEnabledValues: [Bool] = []
        private(set) var failureMessages: [String] = []
        private(set) var failureNotificationEnabledValues: [Bool] = []
        /// One for each failure. A test can report an error long after its rip.
        private(set) var failureErrorLoggers: [@Sendable (String) async -> Void] = []

        func notifyRipCompleted(
            outputURL: URL,
            sound: CompletionSound,
            isNotificationEnabled: Bool,
            logError: @escaping @Sendable (String) async -> Void
        ) {
            completedOutputURLs.append(outputURL)
            completionSounds.append(sound)
            notificationEnabledValues.append(isNotificationEnabled)
        }

        func notifyRipFailed(
            message: String,
            isNotificationEnabled: Bool,
            logError: @escaping @Sendable (String) async -> Void
        ) {
            failureMessages.append(message)
            failureNotificationEnabledValues.append(isNotificationEnabled)
            failureErrorLoggers.append(logError)
        }
    }
}
