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

/// What the main window shows. Each fact is here once, whatever the phase.
struct RipLifecycleState: Sendable {
    enum Phase: Sendable {
        case idle
        case ready
        case preflighting
        case ripping(RipProgress)
        /// The user chose to stop, but HandBrake hasn't ended yet.
        case stopping(RipProgress)
        case completed
        case ejecting
        case failed
        case canceled
    }

    private(set) var phase = Phase.idle
    /// Nil only while idle.
    private(set) var selectedDVD: DVDVolume?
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
        case .preflighting, .ripping, .stopping:
            return true
        case .idle, .ready, .completed, .ejecting, .failed, .canceled:
            return false
        }
    }

    var isStopping: Bool {
        guard case .stopping = phase else { return false }
        return true
    }

    /// Whether the disc is in use, so nothing else can start with it or replace it.
    var isUsingDVD: Bool {
        if case .ejecting = phase { return true }
        return isEncoding
    }

    var progress: RipProgress {
        switch phase {
        case .idle, .ready, .preflighting, .failed, .canceled:
            return .zero
        case .ripping(let progress), .stopping(let progress):
            return progress
        case .completed, .ejecting:
            return RipProgress(value: 1, remainingTime: 0)
        }
    }

    var canEjectCompletedDVD: Bool {
        guard case .completed = phase else { return false }
        return true
    }

    var commandAvailability: RipCommandAvailability {
        RipCommandAvailability(
            canChooseDVD: !isUsingDVD,
            canRip: hasSelectedDVD && !isUsingDVD && !canEjectCompletedDVD,
            canStop: isEncoding && !isStopping,
            canEject: canEjectCompletedDVD,
            canRevealOutput: movieURL != nil,
            canRevealLog: logFileURL != nil
        )
    }

    mutating func selectDVD(_ dvd: DVDVolume) {
        selectedDVD = dvd
        movieURL = nil
        statusMessage = AppStrings.readyToRip(dvd.name)
        phase = .ready
    }

    mutating func clearDVDSelection(statusMessage: String = AppStrings.initialStatusMessage) {
        self = RipLifecycleState()
        self.statusMessage = statusMessage
    }

    /// Counts the rip as under way before anything is created or launched for it,
    /// so quitting asks first and the disc can't be changed.
    mutating func beginPreflight() {
        guard let selectedDVD else { return }
        movieURL = nil
        statusMessage = AppStrings.readyToRip(selectedDVD.name)
        phase = .preflighting
    }

    mutating func beginEncoding(statusMessage: String) {
        guard case .preflighting = phase else { return }
        self.statusMessage = statusMessage
        phase = .ripping(.zero)
    }

    mutating func updateProgress(_ progress: RipProgress) {
        guard case .ripping = phase else { return }
        phase = .ripping(progress)
    }

    /// The rip is still under way until HandBrake has ended.
    mutating func beginStopping() {
        guard isEncoding else { return }
        phase = .stopping(progress)
    }

    mutating func beginEjecting() {
        guard canEjectCompletedDVD else { return }
        phase = .ejecting
    }

    /// The disc is still in, so it can be ejected again.
    mutating func markEjectFailed(statusMessage: String) {
        guard case .ejecting = phase else { return }
        self.statusMessage = statusMessage
        phase = .completed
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
