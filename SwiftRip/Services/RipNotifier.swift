//
//  RipNotifier.swift
//  SwiftRip
//

import Accessibility
import AppKit
import Foundation
import UserNotifications

/// macOS can ask the user before it shows a notification, so `logError` can be called
/// long after the rip that sent it has ended.
protocol RipNotifying: Sendable {
    @MainActor
    func notifyRipCompleted(
        outputURL: URL,
        hasMissingParts: Bool,
        sound: CompletionSound,
        isNotificationEnabled: Bool,
        logError: @escaping @Sendable (String) async -> Void
    )

    @MainActor
    func notifyRipFailed(
        message: String,
        isNotificationEnabled: Bool,
        logError: @escaping @Sendable (String) async -> Void
    )
}

nonisolated struct RipNotification: Sendable {
    let title: String
    let body: String
    let hasSound: Bool

    var content: UNNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = hasSound ? .default : nil
        return content
    }
}

struct SystemRipNotifier: RipNotifying {
    typealias Delivery = @MainActor @Sendable (RipNotification) async throws -> Void

    private let deliver: Delivery
    private let announce: @MainActor @Sendable (String) -> Void

    init(
        deliver: @escaping Delivery = Self.deliverToNotificationCenter,
        announce: @escaping @MainActor @Sendable (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    ) {
        self.deliver = deliver
        self.announce = announce
    }

    /// The user chooses the sound for a finished rip, which can be none. SwiftRip
    /// plays it here, so the notification has no sound of its own. Both can be off,
    /// so VoiceOver is always told. A failed rip, or a movie with parts missing, has an
    /// alert, which it reads.
    @MainActor
    func notifyRipCompleted(
        outputURL: URL,
        hasMissingParts: Bool,
        sound: CompletionSound,
        isNotificationEnabled: Bool,
        logError: @escaping @Sendable (String) async -> Void
    ) {
        if let soundName = sound.soundName {
            NSSound(named: soundName)?.play()
        }
        if !hasMissingParts {
            announce(AppStrings.ripCompleteNotificationTitle)
        }

        guard isNotificationEnabled else { return }

        let fileName = outputURL.lastPathComponent
        showNotification(
            title: hasMissingParts ? AppStrings.missingPartsTitle : AppStrings.ripCompleteNotificationTitle,
            body: hasMissingParts
                ? AppStrings.missingParts(fileName: fileName)
                : AppStrings.ripCompleteNotificationBody(fileName: fileName),
            errorPrefix: AppStrings.ripNotificationCompletionErrorPrefix,
            hasSound: false,
            logError: logError
        )
    }

    @MainActor
    func notifyRipFailed(
        message: String,
        isNotificationEnabled: Bool,
        logError: @escaping @Sendable (String) async -> Void
    ) {
        guard isNotificationEnabled else { return }

        showNotification(
            title: AppStrings.ripFailedTitle,
            body: message,
            errorPrefix: AppStrings.ripNotificationFailureErrorPrefix,
            hasSound: true,
            logError: logError
        )
    }

    @MainActor
    private func showNotification(
        title: String,
        body: String,
        errorPrefix: String,
        hasSound: Bool,
        logError: @escaping @Sendable (String) async -> Void
    ) {
        Task {
            do {
                try await deliver(RipNotification(title: title, body: body, hasSound: hasSound))
            } catch {
                await logError("\(errorPrefix): \(error.localizedDescription)")
            }
        }
    }

    @MainActor
    private static func deliverToNotificationCenter(_ notification: RipNotification) async throws {
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]) else { return }

        try await center.add(UNNotificationRequest(
            identifier: UUID().uuidString,
            content: notification.content,
            trigger: nil
        ))
    }
}
