//
//  MainWindowAlerts.swift
//  SwiftRip
//

import AppKit
import Observation
import SwiftUI

struct AppAlert: Identifiable {
    enum Kind {
        case usageNotice
        case warning
    }

    let id = UUID()
    let kind: Kind
    let title: String
    let message: String

    static var usageNotice: AppAlert {
        AppAlert(
            kind: .usageNotice,
            title: AppStrings.usageNoticeTitle,
            message: AppStrings.usageNoticeMessage
        )
    }

    static func warning(title: String, message: String) -> AppAlert {
        AppAlert(kind: .warning, title: title, message: message)
    }
}

/// The main window's alerts: whether to stop the rip, and one-off messages.
@MainActor
@Observable
final class MainWindowAlerts {
    var current: AppAlert?

    @ObservationIgnored
    let interruptionCoordinator: RipInterruptionCoordinator

    init(interruptionCoordinator: RipInterruptionCoordinator) {
        self.interruptionCoordinator = interruptionCoordinator
    }

    /// Makes room for what a rip that has ended leads to. "Stop Rip?" can still be
    /// asking about it, and a window shows one alert or panel at a time, so this
    /// withdraws the question and waits for the screen to clear.
    func ripDidEnd() async {
        interruptionCoordinator.clearPendingRequest()
        await interruptionCoordinator.window?.sheetsDidEnd()
    }

    /// Says why a rip failed.
    func showRipFailure(_ message: String, isCurrent: () -> Bool) async {
        await show(.warning(title: AppStrings.ripFailedTitle, message: message), isCurrent: isCurrent)
    }

    /// Says that a finished movie isn't whole.
    func showMissingParts(_ message: String, isCurrent: () -> Bool) async {
        await show(.warning(title: AppStrings.missingPartsTitle, message: message), isCurrent: isCurrent)
    }

    /// Waits until the screen is clear. By then the user may have moved on, which
    /// `isCurrent` checks.
    private func show(_ alert: AppAlert, isCurrent: () -> Bool) async {
        await ripDidEnd()

        guard isCurrent() else { return }
        current = alert
    }
}

private extension NSWindow {
    /// Returns once no sheet is attached. SwiftUI shows alerts as sheets but
    /// doesn't say when one has left the screen, so this asks AppKit.
    func sheetsDidEnd() async {
        while attachedSheet != nil, !Task.isCancelled {
            let endings = NotificationCenter.default
                .notifications(named: NSWindow.didEndSheetNotification, object: self)
                .map { _ in () }
            for await _ in endings { break }
        }
    }
}

struct MainWindowAlertsModifier: ViewModifier {
    @Bindable var alerts: MainWindowAlerts
    let stopRip: @MainActor () async -> Void
    let acknowledgeUsageNotice: () -> Void

    func body(content: Content) -> some View {
        content
            .background(WindowCloseConfirmationGate(interruptionCoordinator: alerts.interruptionCoordinator))
            .alert(AppStrings.stopRipConfirmationTitle, isPresented: stopRipConfirmationBinding) {
                Button(AppStrings.keepRippingTitle, role: .cancel) {
                    alerts.interruptionCoordinator.clearPendingRequest()
                }

                Button(AppStrings.stopTitle, role: .destructive) {
                    alerts.interruptionCoordinator.confirmPendingRequest(stopRip: stopRip)
                }
            } message: {
                Text(AppStrings.stopRipConfirmationMessage)
            }
            .alert(alerts.current?.title ?? "", isPresented: currentAlertBinding, presenting: alerts.current) { alert in
                switch alert.kind {
                case .warning:
                    Button(AppStrings.settingsOKTitle) {}
                case .usageNotice:
                    Button(AppStrings.usageNoticeAcknowledgeTitle) {
                        acknowledgeUsageNotice()
                    }

                    Button(AppStrings.quitTitle, role: .cancel) {
                        NSApp.terminate(nil)
                    }
                }
            } message: { alert in
                Text(alert.message)
            }
    }

    private var stopRipConfirmationBinding: Binding<Bool> {
        Binding {
            alerts.interruptionCoordinator.hasPendingRequest
        } set: { isPresented in
            if !isPresented {
                alerts.interruptionCoordinator.clearPendingRequest()
            }
        }
    }

    private var currentAlertBinding: Binding<Bool> {
        Binding {
            alerts.current != nil
        } set: { isPresented in
            if !isPresented {
                alerts.current = nil
            }
        }
    }
}
