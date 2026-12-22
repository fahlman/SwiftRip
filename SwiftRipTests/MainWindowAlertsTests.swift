//
//  MainWindowAlertsTests.swift
//  SwiftRipTests
//

import AppKit
import SwiftUI
import Testing
@testable import SwiftRip

/// These show the app's real alerts in a window and follow its sheets, since
/// whether one alert can replace another is up to SwiftUI.
@MainActor
struct MainWindowAlertsTests {

    @Test(.timeLimit(.minutes(1)))
    func aFailureReplacesTheStopQuestion() async {
        let host = await AlertHost.make()
        defer { host.close() }

        host.interruptionCoordinator.requestAppQuitConfirmation()
        #expect(await host.nextSheetEvent() == .began("Stop Rip?"))

        // The rip fails before the question is answered.
        await host.alerts.showFailure(title: "Rip Failed", message: "No output file.") { true }
        #expect(await host.nextSheetEvent() == .ended)
        #expect(await host.nextSheetEvent() == .began("Rip Failed: No output file."))

        // An answer that comes after the rip has ended does nothing.
        host.interruptionCoordinator.confirmPendingRequest { host.recordStop() }

        host.alerts.current = nil
        #expect(await host.nextSheetEvent() == .ended)

        host.close()
        #expect(await host.nextSheetEvent() == nil)
        #expect(host.stopCount == 0)
        #expect(host.quitCount == 0)
    }

    @Test(.timeLimit(.minutes(1)))
    func eachFailedAttemptIsShownOnce() async {
        let host = await AlertHost.make()
        defer { host.close() }

        await host.alerts.showFailure(title: "Rip Failed", message: "First.") { true }
        #expect(await host.nextSheetEvent() == .began("Rip Failed: First."))

        // A retry started from the menu bar can fail with the first alert still up.
        let retry = Task { await host.alerts.showFailure(title: "Rip Failed", message: "Second.") { true } }
        #expect(host.clickDefaultButton())
        #expect(await host.nextSheetEvent() == .ended)
        await retry.value
        #expect(await host.nextSheetEvent() == .began("Rip Failed: Second."))
        #expect(host.clickDefaultButton())
        #expect(await host.nextSheetEvent() == .ended)

        host.close()
        #expect(await host.nextSheetEvent() == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func aFailureTheUserHasMovedOnFromIsNotShown() async {
        let host = await AlertHost.make()
        defer { host.close() }

        host.interruptionCoordinator.requestAppQuitConfirmation()
        #expect(await host.nextSheetEvent() == .began("Stop Rip?"))

        // Another rip has started by the time the question is gone.
        await host.alerts.showFailure(title: "Rip Failed", message: "Out of date.") { false }
        #expect(await host.nextSheetEvent() == .ended)
        #expect(host.alerts.current == nil)

        host.close()
        #expect(await host.nextSheetEvent() == nil)
    }

    /// SwiftUI runs its window through its own delegate, which the check for a rip
    /// stands in front of.
    @Test(.timeLimit(.minutes(1)))
    func theWindowsOwnDelegateStillGetsItsCalls() async {
        let ownDelegate = OwnWindowDelegate()
        let window = makeWindow(delegate: ownDelegate)
        defer { window.close() }

        let interruptionCoordinator = RipInterruptionCoordinator {}
        let gate = WindowCloseConfirmationGate(interruptionCoordinator: interruptionCoordinator).makeCoordinator()
        gate.attach(to: window)
        await RipTestSupport.waitUntil { window.delegate === gate }

        #expect(window.undoManager === ownDelegate.undoManager)

        interruptionCoordinator.isRipActive = { true }
        window.performClose(nil)
        #expect(interruptionCoordinator.pendingRequest == .windowClose)
        #expect(!ownDelegate.hasClosed)

        interruptionCoordinator.isRipActive = { false }
        window.performClose(nil)
        #expect(ownDelegate.hasClosed)
    }

    /// AppKit goes on sending what the window's own delegate wants, so that delegate
    /// has to last as long as the check stands in front of it.
    @Test(.timeLimit(.minutes(1)))
    func theWindowsOwnDelegateLastsUntilItsBackInPlace() async throws {
        var ownDelegate: OwnWindowDelegate? = OwnWindowDelegate()
        let window = makeWindow(delegate: ownDelegate)
        defer { window.close() }

        let gate = WindowCloseConfirmationGate(interruptionCoordinator: RipInterruptionCoordinator {}).makeCoordinator()
        gate.attach(to: window)
        await RipTestSupport.waitUntil { window.delegate === gate }

        weak let delegateInUse = ownDelegate
        ownDelegate = nil
        let keptDelegate = try #require(delegateInUse)

        gate.detach()
        #expect(window.delegate === keptDelegate)
    }

    private func makeWindow(delegate: NSWindowDelegate?) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.delegate = delegate
        window.orderFront(nil)
        return window
    }
}

@MainActor
private final class OwnWindowDelegate: NSObject, NSWindowDelegate {
    let undoManager = UndoManager()
    private(set) var hasClosed = false

    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? {
        undoManager
    }

    func windowWillClose(_ notification: Notification) {
        hasClosed = true
    }
}

/// A window with the main window's alerts, and a record of the sheets it shows.
@MainActor
private final class AlertHost: NSObject {
    enum SheetEvent: Equatable {
        case began(String)
        case ended
    }

    let interruptionCoordinator: RipInterruptionCoordinator
    let alerts: MainWindowAlerts
    private(set) var stopCount = 0
    var quitCount: Int { quits.count }

    private final class Quits {
        var count = 0
    }

    private let quits: Quits
    private let window: NSWindow
    private let sheetEvents = AsyncStream<SheetEvent>.makeStream()

    /// Returns once the window is up and its alerts know which one it is, as they do
    /// long before a rip can fail.
    static func make() async -> AlertHost {
        let host = AlertHost()
        while host.interruptionCoordinator.window == nil, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return host
    }

    private override init() {
        let quits = Quits()
        self.quits = quits
        interruptionCoordinator = RipInterruptionCoordinator { quits.count += 1 }
        alerts = MainWindowAlerts(interruptionCoordinator: interruptionCoordinator)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()

        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sheetWillBegin), name: NSWindow.willBeginSheetNotification, object: window)
        center.addObserver(self, selector: #selector(sheetDidEnd), name: NSWindow.didEndSheetNotification, object: window)

        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Color.clear.modifier(MainWindowAlertsModifier(
            alerts: alerts,
            stopRip: { [weak self] in self?.recordStop() },
            acknowledgeUsageNotice: {}
        )))
        window.orderFront(nil)
    }

    /// The next sheet to begin or end, or nil once the window is closed.
    func nextSheetEvent() async -> SheetEvent? {
        for await event in sheetEvents.stream {
            return event
        }
        return nil
    }

    func clickDefaultButton() -> Bool {
        guard let button = window.attachedSheet?.defaultButtonCell else { return false }
        button.performClick(nil)
        return true
    }

    func recordStop() {
        stopCount += 1
    }

    func close() {
        sheetEvents.continuation.finish()
        window.close()
    }

    /// Only one of the two can be asking to be shown as a sheet begins.
    @objc private func sheetWillBegin() {
        let requested = [
            interruptionCoordinator.hasPendingRequest ? AppStrings.stopRipConfirmationTitle : nil,
            alerts.current.map { "\($0.title): \($0.message)" }
        ]
        sheetEvents.continuation.yield(.began(requested.compactMap(\.self).joined(separator: " and ")))
    }

    @objc private func sheetDidEnd() {
        sheetEvents.continuation.yield(.ended)
    }
}
