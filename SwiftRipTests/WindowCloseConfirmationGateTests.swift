//
//  WindowCloseConfirmationGateTests.swift
//  SwiftRipTests
//

import AppKit
import Testing
@testable import SwiftRip

/// Which window the gate stands in. None of these windows is ever shown.
@MainActor
struct WindowCloseConfirmationGateTests {
    private let interruptionCoordinator = RipInterruptionCoordinator(quitApp: {})
    private let gate: WindowCloseConfirmationGate.Coordinator

    init() {
        gate = WindowCloseConfirmationGate.Coordinator(interruptionCoordinator: interruptionCoordinator)
    }

    /// The gate takes its place a moment after the view is in the window.
    @Test func leavingBeforeItsTurnLeavesTheWindowAlone() async {
        let (window, delegate) = makeWindow()
        gate.attach(to: window)
        let installation = gate.installation
        gate.detach()
        await installation?.value

        #expect(window.delegate === delegate)
    }

    @Test(arguments: [true, false])
    func movingToAnotherWindowGivesTheFirstItsDelegateBack(isInstalledFirst: Bool) async {
        let (firstWindow, firstDelegate) = makeWindow()
        let (secondWindow, secondDelegate) = makeWindow()
        gate.attach(to: firstWindow)
        let firstInstallation = gate.installation
        if isInstalledFirst {
            await firstInstallation?.value
        }
        gate.attach(to: secondWindow)
        await firstInstallation?.value
        await gate.installation?.value

        #expect(firstWindow.delegate === firstDelegate)
        #expect(secondWindow.delegate === gate)
        #expect(interruptionCoordinator.window === secondWindow)

        secondWindow.delegate?.windowDidMove?(Notification(name: NSWindow.didMoveNotification, object: secondWindow))
        #expect(firstDelegate.moveCount == 0)
        #expect(secondDelegate.moveCount == 1)

        interruptionCoordinator.isRipActive = { true }
        #expect(secondWindow.delegate?.windowShouldClose?(secondWindow) == false)
        #expect(interruptionCoordinator.pendingRequest == .windowClose)
    }

    @Test func leavingKeepsADelegateSetSinceThen() async {
        let (window, _) = makeWindow()
        gate.attach(to: window)
        await gate.installation?.value
        let laterDelegate = WindowDelegate()
        window.delegate = laterDelegate
        gate.detach()

        #expect(window.delegate === laterDelegate)
    }

    private func makeWindow() -> (NSWindow, WindowDelegate) {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let delegate = WindowDelegate()
        window.delegate = delegate
        return (window, delegate)
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        private(set) var moveCount = 0

        func windowDidMove(_ notification: Notification) {
            moveCount += 1
        }
    }
}
