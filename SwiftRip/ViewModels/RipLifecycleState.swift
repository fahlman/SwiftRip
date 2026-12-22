//
//  RipLifecycleState.swift
//  SwiftRip
//

import Foundation

struct RipCommandAvailability: Equatable, Sendable {
    let canChooseDVD: Bool
    let canRip: Bool
    let canStop: Bool
    let canEject: Bool
    let canRevealOutput: Bool
    let canRevealLog: Bool
}

struct RipProgress: Equatable, Sendable {
    static let zero = RipProgress(value: 0)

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
}

/// What the main window shows. Each fact is here once, whatever the phase.
struct RipLifecycleState: Sendable {
    enum Phase: Sendable {
        case idle
        case ready
        case preflighting
        case ripping(RipProgress)
        case completed
        case failed
        case canceled
    }

    private(set) var phase = Phase.idle
    /// Nil only while idle.
    private(set) var selectedDVD: DVDVolume?
    /// The name the next or current rip asks for. Another app's file can be there by
    /// the time the rip ends.
    private(set) var outputURL: URL?
    /// The current or last rip's own file: where HandBrake is writing it, then where it
    /// ended up. Nil until HandBrake has scanned the disc, and if the rip left no file.
    var movieURL: URL?
    var logFileURL: URL?
    var statusMessage = AppStrings.initialStatusMessage

    var hasSelectedDVD: Bool {
        selectedDVD != nil
    }

    var selectedDVDName: String? {
        selectedDVD?.name
    }

    /// Why the last rip couldn't start or failed. A rip the user stopped isn't
    /// a failure.
    var failureMessage: String? {
        guard case .failed = phase else { return nil }
        return statusMessage
    }

    var isEncoding: Bool {
        switch phase {
        case .preflighting, .ripping:
            return true
        case .idle, .ready, .completed, .failed, .canceled:
            return false
        }
    }

    var progress: Double {
        switch phase {
        case .idle, .ready, .preflighting, .failed, .canceled:
            return 0
        case .ripping(let progress):
            return progress.value
        case .completed:
            return 1
        }
    }

    var estimatedRemainingTime: TimeInterval? {
        switch phase {
        case .ripping(let progress):
            return progress.remainingTime
        case .completed:
            return 0
        case .idle, .ready, .preflighting, .failed, .canceled:
            return nil
        }
    }

    var canEjectCompletedDVD: Bool {
        guard case .completed = phase else { return false }
        return true
    }

    var primaryAction: RipPrimaryAction {
        switch phase {
        case .idle:
            return .chooseDVD
        case .ready, .failed, .canceled:
            return .rip
        case .preflighting, .ripping:
            return .stop
        case .completed:
            return .eject
        }
    }

    var commandAvailability: RipCommandAvailability {
        RipCommandAvailability(
            canChooseDVD: !isEncoding,
            canRip: primaryAction == .rip,
            canStop: primaryAction == .stop,
            canEject: primaryAction == .eject,
            canRevealOutput: movieURL != nil,
            canRevealLog: logFileURL != nil
        )
    }

    mutating func selectDVD(_ dvd: DVDVolume, outputURL: URL, statusMessage: String) {
        selectedDVD = dvd
        self.outputURL = outputURL
        movieURL = nil
        self.statusMessage = statusMessage
        phase = .ready
    }

    mutating func setOutputURL(_ outputURL: URL) {
        guard hasSelectedDVD, !isEncoding else { return }
        self.outputURL = outputURL
        phase = .ready
    }

    mutating func clearDVDSelection(statusMessage: String = AppStrings.initialStatusMessage) {
        self = RipLifecycleState()
        self.statusMessage = statusMessage
    }

    /// Counts the rip as under way before anything is created or launched for it,
    /// so quitting asks first and the disc can't be changed.
    mutating func beginPreflight(outputURL: URL) {
        guard hasSelectedDVD else { return }
        self.outputURL = outputURL
        movieURL = nil
        phase = .preflighting
    }

    mutating func beginEncoding(statusMessage: String) {
        guard isEncoding else { return }
        self.statusMessage = statusMessage
        phase = .ripping(.zero)
    }

    mutating func updateProgress(_ value: Double, remainingTime: TimeInterval?) {
        guard case .ripping = phase else { return }
        phase = .ripping(RipProgress(value: value, remainingTime: remainingTime))
    }

    mutating func markCompleted(statusMessage: String) {
        endRip(as: .completed, statusMessage: statusMessage)
    }

    mutating func markFailed(statusMessage: String) {
        endRip(as: .failed, statusMessage: statusMessage)
    }

    mutating func markCanceled(statusMessage: String) {
        endRip(as: .canceled, statusMessage: statusMessage)
    }

    private mutating func endRip(as phase: Phase, statusMessage: String) {
        guard isEncoding else { return }
        self.statusMessage = statusMessage
        self.phase = phase
    }
}
