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
}
