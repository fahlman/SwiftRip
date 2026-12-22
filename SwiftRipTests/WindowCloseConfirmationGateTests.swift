//
//  WindowCloseConfirmationGateTests.swift
//  SwiftRipTests
//

import AppKit
import Testing
@testable import SwiftRip

/// None of these windows is ever shown.
@MainActor
struct WindowCloseConfirmationGateTests {
    private let interruptionCoordinator = RipInterruptionCoordinator(quitApp: {})
    private let gate: WindowCloseConfirmationGate.Coordinator

    init() {
        gate = WindowCloseConfirmationGate.Coordinator(interruptionCoordinator: interruptionCoordinator)
    }

    @Test func standsInFrontOfTheWindowsOwnDelegate() async {
        let (window, delegate) = makeWindow()
        gate.attach(to: window)
        await gate.installation?.value

        #expect(window.delegate === gate)
        window.delegate?.windowDidMove?(Notification(name: NSWindow.didMoveNotification, object: window))
        #expect(delegate.moveCount == 1)

        delegate.allowsClosing = false
        #expect(window.delegate?.windowShouldClose?(window) == false)
        #expect(!interruptionCoordinator.hasPendingRequest)

        delegate.allowsClosing = true
        #expect(window.delegate?.windowShouldClose?(window) == true)

        interruptionCoordinator.isRipActive = { true }
        #expect(window.delegate?.windowShouldClose?(window) == false)
        #expect(interruptionCoordinator.pendingRequest == .windowClose)

        gate.detach()
        #expect(window.delegate === delegate)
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
        #expect(firstWindow.delegate?.windowShouldClose?(firstWindow) == true)
        #expect(!interruptionCoordinator.hasPendingRequest)
        #expect(secondWindow.delegate?.windowShouldClose?(secondWindow) == false)
        #expect(interruptionCoordinator.pendingRequest == .windowClose)
    }

    @Test func leavingKeepsADelegateSetSinceThen() async {
        let (window, delegate) = makeWindow()
        gate.attach(to: window)
        await gate.installation?.value
        let laterDelegate = WindowDelegate()
        window.delegate = laterDelegate
        gate.detach()

        #expect(window.delegate === laterDelegate)
        #expect(delegate.moveCount == 0)
    }

    private func makeWindow() -> (NSWindow, WindowDelegate) {
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let delegate = WindowDelegate()
        window.delegate = delegate
        return (window, delegate)
    }

    private final class WindowDelegate: NSObject, NSWindowDelegate {
        var allowsClosing = true
        private(set) var moveCount = 0

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            allowsClosing
        }

        func windowDidMove(_ notification: Notification) {
            moveCount += 1
        }
    }
}
