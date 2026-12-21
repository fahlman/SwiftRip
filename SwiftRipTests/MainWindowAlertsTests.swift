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
        let host = AlertHost()
        defer { host.close() }

        host.interruptionCoordinator.updateRipActivity(true)
        host.interruptionCoordinator.requestAppQuitConfirmation()
        #expect(await host.nextSheetEvent() == .began("Stop Rip?"))

        // The rip fails before the question is answered.
        await host.alerts.showRipFailure("No output file.") { true }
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
        let host = AlertHost()
        defer { host.close() }

        await host.alerts.showRipFailure("First.") { true }
        #expect(await host.nextSheetEvent() == .began("Rip Failed: First."))

        // A retry started from the menu bar can fail with the first alert still up.
        let retry = Task { await host.alerts.showRipFailure("Second.") { true } }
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
        let host = AlertHost()
        defer { host.close() }

        host.interruptionCoordinator.updateRipActivity(true)
        host.interruptionCoordinator.requestAppQuitConfirmation()
        #expect(await host.nextSheetEvent() == .began("Stop Rip?"))

        // Another rip has started by the time the question is gone.
        await host.alerts.showRipFailure("Out of date.") { false }
        #expect(await host.nextSheetEvent() == .ended)
        #expect(host.alerts.current == nil)

        host.close()
        #expect(await host.nextSheetEvent() == nil)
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
    var trace: [String] = []
    let traceStart = ContinuousClock.now
    var quitCount: Int { quits.count }

    private final class Quits {
        var count = 0
    }

    private let quits: Quits
    private let window: NSWindow
    private let sheetEvents = AsyncStream<SheetEvent>.makeStream()

    override init() {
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
        note("willBegin")
        let requested = [
            interruptionCoordinator.hasPendingRequest ? AppStrings.stopRipConfirmationTitle : nil,
            alerts.current.map { "\($0.title): \($0.message)" }
        ]
        sheetEvents.continuation.yield(.began(requested.compactMap(\.self).joined(separator: " and ")))
    }

    @objc private func sheetDidEnd() {
        note("didEnd")
        sheetEvents.continuation.yield(.ended)
    }
}

// TEMPORARY: finds where aFailureReplacesTheStopQuestion stalls. Not for merging.
extension AlertHost {
    func note(_ what: String) {
        let ms = (ContinuousClock.now - traceStart) / .milliseconds(1)
        let sheet = window.attachedSheet.map { "sheet \($0.isVisible ? "visible" : "hidden")" } ?? "no sheet"
        trace.append("\(Int(ms))ms \(what) [\(sheet), \(window.sheets.count) queued, pending \(interruptionCoordinator.hasPendingRequest), current \(alerts.current != nil)]")
    }
}

@MainActor
struct AlertStallTrace {
    @Test(arguments: ["as tested", "settle before replacing", "settle before closing"])
    func trace(_ variant: String) async {
        let load = (0..<4).map { _ in Thread { while !Thread.current.isCancelled {} } }
        load.forEach { $0.start() }
        var stalls: [String] = []
        for run in 0..<20 {
            let host = AlertHost()
            var finished = false
            let scenario = Task {
                host.interruptionCoordinator.updateRipActivity(true)
                host.interruptionCoordinator.requestAppQuitConfirmation()
                _ = await host.nextSheetEvent()
                host.note("test saw question begin")
                if variant == "settle before replacing" { try? await Task.sleep(for: .milliseconds(600)) }
                host.note("showRipFailure called")
                await host.alerts.showRipFailure("No output file.") { true }
                host.note("showRipFailure returned")
                _ = await host.nextSheetEvent()
                host.note("test saw question end")
                _ = await host.nextSheetEvent()
                host.note("test saw failure begin")
                if variant == "settle before closing" { try? await Task.sleep(for: .milliseconds(600)) }
                host.alerts.current = nil
                host.note("current cleared")
                _ = await host.nextSheetEvent()
                host.note("test saw failure end")
                finished = true
            }
            for _ in 0..<60 where !finished { try? await Task.sleep(for: .milliseconds(100)) }
            if !finished {
                host.note("STALLED")
                stalls.append("run \(run): " + host.trace.joined(separator: " | "))
            } else if run == 0 {
                stalls.append("run 0 was fine: " + host.trace.joined(separator: " | "))
            }
            host.close()
            if !finished, host.interruptionCoordinator.window?.attachedSheet == nil { scenario.cancel() }
        }
        load.forEach { $0.cancel() }
        Issue.record("TRACE \(variant): \(stalls.joined(separator: " ## "))")
    }
}
