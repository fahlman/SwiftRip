//
//  RipCompletionNotifier.swift
//  SwiftRip
//

import AppKit
import Foundation
import UserNotifications

protocol RipNotifying: Sendable {
    @MainActor
    func notifyRipCompleted(
        outputURL: URL,
        sound: CompletionSound,
        isNotificationEnabled: Bool,
        logError: @escaping @MainActor @Sendable (String) -> Void
    )

    @MainActor
    func notifyRipFailed(
        outputURL: URL,
        exitCode: Int32,
        isNotificationEnabled: Bool,
        logError: @escaping @MainActor @Sendable (String) -> Void
    )

    @MainActor
    func notifyRipFailed(
        outputURL: URL,
        message: String,
        isNotificationEnabled: Bool,
        logError: @escaping @MainActor @Sendable (String) -> Void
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

    init(deliver: @escaping Delivery = Self.deliverToNotificationCenter) {
        self.deliver = deliver
    }

    /// The user chooses the sound for a finished rip, which can be none. SwiftRip
    /// plays it here, so the notification has no sound of its own.
    @MainActor
    func notifyRipCompleted(
        outputURL: URL,
        sound: CompletionSound,
        isNotificationEnabled: Bool,
        logError: @escaping @MainActor @Sendable (String) -> Void
    ) {
        if let soundName = sound.soundName {
            NSSound(named: soundName)?.play()
        }

        guard isNotificationEnabled else { return }

        showNotification(
            title: AppStrings.ripCompleteNotificationTitle,
            body: AppStrings.ripCompleteNotificationBody(fileName: outputURL.lastPathComponent),
            errorPrefix: AppStrings.ripNotificationCompletionErrorPrefix,
            hasSound: false,
            logError: logError
        )
    }

    @MainActor
    func notifyRipFailed(
        outputURL: URL,
        exitCode: Int32,
        isNotificationEnabled: Bool,
        logError: @escaping @MainActor @Sendable (String) -> Void
    ) {
        guard isNotificationEnabled else { return }

        showNotification(
            title: AppStrings.ripFailedNotificationTitle,
            body: AppStrings.ripFailedNotificationBody(fileName: outputURL.lastPathComponent, exitCode: exitCode),
            errorPrefix: AppStrings.ripNotificationFailureErrorPrefix,
            hasSound: true,
            logError: logError
        )
    }

    @MainActor
    func notifyRipFailed(
        outputURL: URL,
        message: String,
        isNotificationEnabled: Bool,
        logError: @escaping @MainActor @Sendable (String) -> Void
    ) {
        guard isNotificationEnabled else { return }

        showNotification(
            title: AppStrings.ripFailedNotificationTitle,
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
        logError: @escaping @MainActor @Sendable (String) -> Void
    ) {
        Task {
            do {
                try await deliver(RipNotification(title: title, body: body, hasSound: hasSound))
            } catch {
                logError("\(errorPrefix): \(error.localizedDescription)")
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
