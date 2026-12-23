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

    /// The sound, the notification and the Finder window can all be off.
    @Test func voiceOverIsToldOnlyThatAWholeMovieFinished() async throws {
        var announcements: [String] = []
        let firstContent = try await deliveredContent { notifier in
            notifier.notifyRipFailed(message: "Failed", isNotificationEnabled: false, logError: { _ in })
            for hasMissingParts in [true, false] {
                #expect(announcements.isEmpty)
                notifier.notifyRipCompleted(
                    outputURL: outputURL,
                    hasMissingParts: hasMissingParts,
                    sound: .none,
                    isNotificationEnabled: false,
                    logError: { _ in }
                )
            }
            #expect(announcements == [AppStrings.ripCompleteNotificationTitle])

            // Notifications go out in order, so one sent while they were off would come first.
            notifier.notifyRipFailed(message: "Sent", isNotificationEnabled: true, logError: { _ in })
        } announce: {
            announcements.append($0)
        }

        #expect(firstContent.body == "Sent")
        #expect(announcements == [AppStrings.ripCompleteNotificationTitle])
    }

    private func deliveredContent(
        after notify: (SystemRipNotifier) -> Void,
        announce: @escaping @MainActor @Sendable (String) -> Void = { _ in }
    ) async throws -> UNNotificationContent {
        let (notifications, continuation) = AsyncStream.makeStream(of: RipNotification.self)
        notify(SystemRipNotifier(
            deliver: { notification in
                continuation.yield(notification)
                continuation.finish()
            },
            announce: announce
        ))

        for await notification in notifications {
            return notification.content
        }
        throw CancellationError()
    }
}
