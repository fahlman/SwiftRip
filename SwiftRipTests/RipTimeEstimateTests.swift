//
//  RipTimeEstimateTests.swift
//  SwiftRipTests
//

import Foundation
import Synchronization
import Testing
@testable import SwiftRip

@MainActor
struct RipTimeEstimateTests {

    struct Report: Sendable {
        let secondsIn: TimeInterval
        let output: String
        let remainingTime: TimeInterval?
    }

    /// HandBrake doesn't always say how long is left, so SwiftRip works it out from the
    /// time so far, once there's enough of it to go by.
    @Test(arguments: [
        Report(secondsIn: 9, output: "25.00 %", remainingTime: nil),
        Report(secondsIn: 20, output: "1.00 %", remainingTime: nil),
        Report(secondsIn: 20, output: "25.00 %", remainingTime: 60),
        Report(secondsIn: 20, output: "100.00 %", remainingTime: nil),
        Report(secondsIn: 20, output: "25.00 % (30.00 fps, avg 28.00 fps, ETA 01h02m03s)", remainingTime: 3_600)
    ])
    func remainingTime(_ report: Report) async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let clock = SettableClock()
        let runner = RipTestSupport.ScriptedHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(
            environment: testEnvironment,
            runner: runner,
            dateProvider: { clock.now }
        )
        let rip = Task { await viewModel.startRip { _ in } }

        // The time so far counts from here.
        await RipTestSupport.waitUntil {
            if case .ripping = viewModel.phase { true } else { false }
        }
        clock.advance(by: report.secondsIn)
        runner.print("Encoding: task 1 of 1, \(report.output)\n")
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        #expect(viewModel.progress.remainingTime == report.remainingTime)

        runner.exit(code: 0)
        _ = await rip.value
    }
}

private nonisolated final class SettableClock: Sendable {
    private let date = Mutex(Date(timeIntervalSince1970: 1_767_323_045))

    var now: Date {
        date.withLock { $0 }
    }

    func advance(by seconds: TimeInterval) {
        date.withLock { $0 += seconds }
    }
}
