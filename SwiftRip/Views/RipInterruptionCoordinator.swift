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

    private(set) var pendingRequest: RipInterruptionRequest?

    /// Asks the rip itself. A copy kept here could still say no just after HandBrake
    /// launched, and quitting then would leave it running.
    @ObservationIgnored
    var isRipActive: @MainActor () -> Bool = { false }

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
        isRipActive()
    }

    func shouldConfirmWindowClose(_ window: NSWindow) -> Bool {
        guard isRipActive() else { return false }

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
    }

    /// Closes the window or quits, as the user just confirmed, but only after
    /// `stopRip` returns. The rip has ended by then, so neither asks again. Takes the
    /// request first, since the alert clears it.
    func confirmPendingRequest(stopRip: @escaping @MainActor () async -> Void) {
        let request = pendingRequest
        let window = pendingWindow
        clearPendingRequest()

        Task {
            await stopRip()

            switch request {
            case .windowClose:
                window?.performClose(nil)
            case .appQuit:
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
