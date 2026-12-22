//
//  RipNotifierTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
import UserNotifications
@testable import SwiftRip

@MainActor
struct RipNotifierTests {
    private let outputURL = URL(fileURLWithPath: "/tmp/Movie.m4v")

    /// "None" has to mean silence, so the notification can't bring its own sound.
    @Test func aFinishedRipsNotificationIsSilent() async throws {
        let content = try await deliveredContent { notifier in
            notifier.notifyRipCompleted(
                outputURL: outputURL,
                sound: .none,
                isNotificationEnabled: true,
                logError: { Issue.record("\($0)") }
            )
        }

        #expect(content.title == AppStrings.ripCompleteNotificationTitle)
        #expect(content.sound == nil)
    }

    @Test func aFailedRipsNotificationHasASound() async throws {
        let content = try await deliveredContent { notifier in
            notifier.notifyRipFailed(
                message: "The output folder does not exist.",
                isNotificationEnabled: true,
                logError: { Issue.record("\($0)") }
            )
        }

        #expect(content.body == "The output folder does not exist.")
        #expect(content.sound == .default)
    }

    /// The sound, the notification and the Finder window can all be off.
    @Test func voiceOverIsToldOnlyThatARipFinished() {
        var announcements: [String] = []
        let notifier = SystemRipNotifier(
            deliver: { _ in Issue.record("Notifications are off") },
            announce: { announcements.append($0) }
        )

        notifier.notifyRipFailed(message: "Failed", isNotificationEnabled: false, logError: { _ in })
        #expect(announcements.isEmpty)

        notifier.notifyRipCompleted(outputURL: outputURL, sound: .none, isNotificationEnabled: false, logError: { _ in })
        #expect(announcements == [AppStrings.ripCompleteNotificationTitle])
    }

    private func deliveredContent(
        after notify: (SystemRipNotifier) -> Void
    ) async throws -> UNNotificationContent {
        let (notifications, continuation) = AsyncStream.makeStream(of: RipNotification.self)
        notify(SystemRipNotifier(
            deliver: { notification in
                continuation.yield(notification)
                continuation.finish()
            },
            announce: { _ in }
        ))

        for await notification in notifications {
            return notification.content
        }
        throw CancellationError()
    }
}
