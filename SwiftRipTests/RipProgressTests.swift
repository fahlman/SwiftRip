//
//  RipProgressTests.swift
//  SwiftRipTests
//

import Foundation
import Observation
import Synchronization
import Testing
@testable import SwiftRip

@MainActor
struct RipProgressTests {
    private final class ChangeCounter: Sendable {
        private let count = Mutex(0)

        var value: Int { count.withLock { $0 } }

        func add() {
            count.withLock { $0 += 1 }
        }
    }

    @Test func everyWholePercentIsShownAsItself() {
        for percent in 0...100 {
            #expect(RipProgress(value: Double(percent) / 100).percent == percent)
        }
    }

    @Test(arguments: [0, 0.4, 59.9, 60, 119, 3_599, 3_600, 5_400, 86_000])
    func showsTheSameRemainingTime(_ remainingTime: TimeInterval) throws {
        let shown = try #require(RipProgress(value: 0.5, remainingTime: remainingTime).asShown.remainingTime)

        #expect(AppStrings.remainingTime(shown) == AppStrings.remainingTime(remainingTime))
    }

    @Test func showsOnlyWhatCanBeSeen() {
        let progress = RipProgress(value: 0.4251, remainingTime: 3_723)

        #expect(progress.asShown == RipProgress(value: 0.4259, remainingTime: 3_700).asShown)
        #expect(progress.asShown != RipProgress(value: 0.4261, remainingTime: 3_723).asShown)
        #expect(progress.asShown != RipProgress(value: 0.4251, remainingTime: 3_599).asShown)
        #expect(progress.asShown.percent == progress.percent)
        #expect(RipProgress(value: 0.2905).asShown.percent == 29)
        #expect(RipProgress(value: 1).asShown == RipProgress(value: 1))
    }

    @Test func reportsThatLookTheSameLeaveTheWindowAlone() async throws {
        let testEnvironment = try RipTestSupport.makeRunnableTestEnvironment()
        defer { testEnvironment.cleanup() }

        let runner = RipTestSupport.ScriptedHandBrakeRunner()
        let viewModel = RipTestSupport.makeRunnableViewModel(environment: testEnvironment, runner: runner)
        let ripTask = Task<Void, Never> {
            await viewModel.startRip { _ in }
        }
        runner.print("Encoding: task 1 of 1, 10.01 % (30.00 fps, avg 30.00 fps, ETA 01h02m03s)\n")
        await RipTestSupport.waitUntil { viewModel.progress.value > 0 }

        let changes = ChangeCounter()
        withObservationTracking {
            _ = viewModel.progress
        } onChange: {
            changes.add()
        }
        runner.print("Encoding: task 1 of 1, 10.02 % (30.00 fps, avg 30.00 fps, ETA 01h02m02s)\n")
        // Events are handled in order, so once this one is in the log, the last one is done.
        runner.print("Something else\n")
        let logURL = try #require(viewModel.logFileURL)
        await RipTestSupport.waitUntil {
            (try? String(contentsOf: logURL, encoding: .utf8))?.contains("Something else") ?? false
        }
        #expect(changes.value == 0)

        runner.print("Encoding: task 1 of 1, 10.20 % (30.00 fps, avg 30.00 fps, ETA 01h02m01s)\n")
        await RipTestSupport.waitUntil { viewModel.progress.value > 0.101 }
        #expect(changes.value == 1)

        runner.exit(code: 0)
        await ripTask.value
    }
}
