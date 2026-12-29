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

/// Asks before the main window closes during a rip, and tells the coordinator which
/// window that is.
///
/// This is AppKit because SwiftUI can't keep the window open until HandBrake has
/// exited. Its `dismissalConfirmationDialog` lets the window close as soon as Stop is
/// clicked, and a rip that fails first couldn't withdraw it. Its
/// `windowDismissBehavior` only turns closing off, without a question.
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

    static func dismantleNSView(_ nsView: WindowObservingView, coordinator: Coordinator) {
        coordinator.detach()
    }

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

    /// The window's delegate, in front of SwiftUI's own. It answers only whether the
    /// window may close. SwiftUI's delegate gets every other call, as if this weren't here.
    final class Coordinator: NSObject, NSWindowDelegate {
        /// Safe without a check by the compiler: it's set on the main actor, and only
        /// AppKit asks the two overrides below about it, on the main thread, as it does
        /// everything with a window's delegate.
        ///
        /// Kept alive while this stands in front of it. AppKit goes on sending what
        /// `responds(to:)` once said yes to, and with nobody to pass it on to, the app
        /// would crash.
        private nonisolated(unsafe) var swiftUIDelegate: NSWindowDelegate?
        private let interruptionCoordinator: RipInterruptionCoordinator
        /// The window the view is in. This can still be about to become its delegate.
        private weak var window: NSWindow?
        private(set) var installation: Task<Void, Never>?

        init(interruptionCoordinator: RipInterruptionCoordinator) {
            self.interruptionCoordinator = interruptionCoordinator
        }

        func attach(to window: NSWindow) {
            guard window !== self.window else { return }

            detach()
            self.window = window
            interruptionCoordinator.window = window

            // SwiftUI may still be setting the window up, with its own delegate.
            installation = Task {
                guard !Task.isCancelled else { return }
                swiftUIDelegate = window.delegate
                window.delegate = self
            }
        }

        /// Gives the window its own delegate back. If the window is already going away,
        /// this keeps that delegate for whatever calls are left.
        func detach() {
            installation?.cancel()
            installation = nil
            defer { window = nil }

            guard let window, window.delegate === self else { return }
            window.delegate = swiftUIDelegate
            swiftUIDelegate = nil
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            if interruptionCoordinator.shouldConfirmWindowClose() {
                return false
            }

            return swiftUIDelegate?.windowShouldClose?(sender) ?? true
        }

        override nonisolated func responds(to selector: Selector!) -> Bool {
            super.responds(to: selector) || swiftUIDelegate?.responds(to: selector) == true
        }

        override nonisolated func forwardingTarget(for selector: Selector!) -> Any? {
            swiftUIDelegate
        }
    }
}
