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

    /// The main window, which `WindowCloseConfirmationGate` is in.
    @ObservationIgnored
    fileprivate(set) weak var window: NSWindow?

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

    func shouldConfirmWindowClose() -> Bool {
        guard isRipActive() else { return false }

        pendingRequest = .windowClose
        return true
    }

    func requestAppQuitConfirmation() {
        pendingRequest = .appQuit
    }

    func clearPendingRequest() {
        pendingRequest = nil
    }

    /// Closes the window or quits, as the user just confirmed, but only after
    /// `stopRip` returns. The rip has ended by then, so neither asks again. Takes the
    /// request first, since the alert clears it. If the rip ended before the answer,
    /// there's no request left and nothing to stop.
    func confirmPendingRequest(stopRip: @escaping @MainActor () async -> Void) {
        guard let request = pendingRequest else { return }
        clearPendingRequest()

        Task {
            await stopRip()

            switch request {
            case .windowClose:
                window?.performClose(nil)
            case .appQuit:
                quitApp()
            }
        }
    }
}

struct WindowCloseConfirmationGate: NSViewRepresentable {
    let interruptionCoordinator: RipInterruptionCoordinator

    func makeCoordinator() -> Coordinator {
        Coordinator(interruptionCoordinator: interruptionCoordinator)
    }

    func makeNSView(context: Context) -> WindowObservingView {
        let view = WindowObservingView()
        view.didMoveToWindow = context.coordinator.attach
        return view
    }

    func updateNSView(_ nsView: WindowObservingView, context: Context) {}

    /// Says when it's in a window. SwiftUI updates a view before that, and might
    /// not update it again.
    final class WindowObservingView: NSView {
        var didMoveToWindow: (@MainActor (NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window {
                didMoveToWindow?(window)
            }
        }
    }

    final class Coordinator: NSObject, NSWindowDelegate {
        weak var previousDelegate: NSWindowDelegate?
        private let interruptionCoordinator: RipInterruptionCoordinator

        init(interruptionCoordinator: RipInterruptionCoordinator) {
            self.interruptionCoordinator = interruptionCoordinator
        }

        func attach(to window: NSWindow) {
            interruptionCoordinator.window = window

            // SwiftUI may still be setting the window up, with its own delegate.
            Task {
                guard window.delegate !== self else { return }
                previousDelegate = window.delegate
                window.delegate = self
            }
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            if interruptionCoordinator.shouldConfirmWindowClose() {
                return false
            }

            return previousDelegate?.windowShouldClose?(sender) ?? true
        }
    }
}
