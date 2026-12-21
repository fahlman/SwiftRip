//
//  RipInterruptionCoordinator.swift
//  SwiftRip
//

import AppKit
import Observation
import SwiftUI

enum RipInterruptionRequest {
    case windowClose
    case appQuit
}

@MainActor
@Observable
final class RipInterruptionCoordinator {
    static let shared = RipInterruptionCoordinator()

    var isRipActive = false
    private(set) var pendingRequest: RipInterruptionRequest?
    private(set) var shouldAllowConfirmedAppQuit = false
    private(set) var shouldAllowConfirmedWindowClose = false

    @ObservationIgnored
    weak var pendingWindow: NSWindow?

    @ObservationIgnored
    private let quitApp: @MainActor () -> Void

    init(quitApp: @escaping @MainActor () -> Void = { NSApp.terminate(nil) }) {
        self.quitApp = quitApp
    }

    var hasPendingRequest: Bool {
        pendingRequest != nil
    }

    var shouldConfirmAppQuit: Bool {
        isRipActive && !shouldAllowConfirmedAppQuit
    }

    func updateRipActivity(_ isRipActive: Bool) {
        self.isRipActive = isRipActive

        if !isRipActive {
            clearPendingRequest()
        }
    }

    func shouldConfirmWindowClose(_ window: NSWindow) -> Bool {
        guard isRipActive, !shouldAllowConfirmedWindowClose else { return false }

        pendingWindow = window
        pendingRequest = .windowClose
        return true
    }

    func requestAppQuitConfirmation() {
        pendingRequest = .appQuit
    }

    func clearPendingRequest() {
        pendingRequest = nil
        pendingWindow = nil
        shouldAllowConfirmedAppQuit = false
        shouldAllowConfirmedWindowClose = false
    }

    /// Closes the window or quits, as the user just confirmed, but only after
    /// `stopRip` returns. Takes the request first, since the alert clears it.
    func confirmPendingRequest(stopRip: @escaping @MainActor () async -> Void) {
        let request = pendingRequest
        let window = pendingWindow
        clearPendingRequest()

        Task {
            await stopRip()

            switch request {
            case .windowClose:
                shouldAllowConfirmedWindowClose = true
                window?.performClose(nil)
                shouldAllowConfirmedWindowClose = false
            case .appQuit:
                shouldAllowConfirmedAppQuit = true
                quitApp()
            case nil:
                break
            }
        }
    }
}

struct WindowCloseConfirmationGate: NSViewRepresentable {

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        Task { @MainActor in
            guard let window = nsView.window, window.delegate !== context.coordinator else { return }
            context.coordinator.previousDelegate = window.delegate
            window.delegate = context.coordinator
        }
    }

    final class Coordinator: NSObject, NSWindowDelegate {
        weak var previousDelegate: NSWindowDelegate?

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            if RipInterruptionCoordinator.shared.shouldConfirmWindowClose(sender) {
                return false
            }

            return previousDelegate?.windowShouldClose?(sender) ?? true
        }
    }
}
