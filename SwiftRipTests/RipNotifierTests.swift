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
    @Test(arguments: [false, true])
    func aFinishedRipsNotificationIsSilent(_ hasMissingParts: Bool) async throws {
        let content = try await deliveredContent { notifier in
            notifier.notifyRipCompleted(
                outputURL: outputURL,
                hasMissingParts: hasMissingParts,
                sound: .none,
                isNotificationEnabled: true,
                logError: { Issue.record("\($0)") }
            )
        }

        #expect(content.title == (
            hasMissingParts ? AppStrings.missingPartsTitle : AppStrings.ripCompleteNotificationTitle
        ))
        #expect(content.body.contains("Movie.m4v"))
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

    private func deliveredContent(
        after notify: (SystemRipNotifier) -> Void
    ) async throws -> UNNotificationContent {
        let (notifications, continuation) = AsyncStream.makeStream(of: RipNotification.self)
        notify(SystemRipNotifier { notification in
            continuation.yield(notification)
            continuation.finish()
        })

        for await notification in notifications {
            return notification.content
        }
        throw CancellationError()
    }
}
