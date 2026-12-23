//
//  RipProgress.swift
//  SwiftRip
//

import Foundation

/// How far a rip is. Only sensible values get in, so nothing that shows them has to check.
nonisolated struct RipProgress: Equatable, Sendable {
    static let zero = RipProgress(value: 0)

    /// From 0 to 1.
    let value: Double
    let remainingTime: TimeInterval?

    init(value: Double, remainingTime: TimeInterval? = nil) {
        self.value = min(max(value, 0), 1)

        if let remainingTime, remainingTime.isFinite, remainingTime >= 0 {
            self.remainingTime = remainingTime
        } else {
            self.remainingTime = nil
        }
    }

    /// Whole percents, by way of tenths: 0.29 times 100 is just under 29.
    var percent: Int {
        Int((value * 1_000).rounded(.down)) / 10
    }

    /// Only as exact as the window shows it, so two that look the same are equal. A
    /// tenth of a percent barely moves the bar, and the time is shown in one unit.
    var asShown: RipProgress {
        RipProgress(
            value: (value * 1_000).rounded(.down) / 1_000,
            remainingTime: remainingTime.map { time in
                let unit: TimeInterval = time < 60 ? 1 : time < 3_600 ? 60 : 3_600
                return (time / unit).rounded(.down) * unit
            }
        )
    }
}
