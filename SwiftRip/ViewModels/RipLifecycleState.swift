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
        /// With why its disc is still in the drive, if ejecting it failed.
        case completed(ejectFailureMessage: String?)
        case ejecting
        case failed(message: String)
        case canceled
    }

    private(set) var phase = Phase.idle
    /// Nil while idle, and once the last rip's disc is gone.
    private(set) var selectedDVD: DVDVolume?
    /// The disc went away while it was in use. It's let go when that ends.
    private var isDVDGone = false
    /// The current or last rip's own file: where HandBrake is writing it, then where it
    /// ended up. Nil until HandBrake has scanned the disc, and if the rip left no file.
    var movieURL: URL?
    /// Whether the last rip's movie isn't whole, because the disc couldn't be read all
    /// the way. It's still true once the disc is gone.
    private(set) var movieHasMissingParts = false
    var logFileURL: URL?

    var hasSelectedDVD: Bool {
        selectedDVD != nil
    }

    var selectedDVDName: String? {
        selectedDVD?.name
    }

    /// Why the last rip couldn't start or failed. A rip the user stopped isn't
    /// a failure.
    var failureMessage: String? {
        guard case .failed(let message) = phase else { return nil }
        return message
    }

    /// Why the last try to eject the disc failed. Trying again clears it.
    var ejectFailureMessage: String? {
        guard case .completed(let ejectFailureMessage) = phase else { return nil }
        return ejectFailureMessage
    }

    /// What VoiceOver says for the disc's picture. The disc's name, the progress and
    /// the remaining time are read from their own places in the window.
    var spokenStatus: String {
        guard hasSelectedDVD else { return AppStrings.dvdStatusNoDVD }

        switch phase {
        case .idle:
            return AppStrings.dvdStatusNoDVD
        case .ready:
            return AppStrings.dvdStatusReady
        case .preflighting:
            return AppStrings.dvdStatusStarting
        case .ripping:
            return AppStrings.dvdStatusRipping
        case .stopping:
            return AppStrings.ripStopping
        case .completed:
            return movieHasMissingParts ? AppStrings.missingPartsTitle : AppStrings.ripCompleteNotificationTitle
        case .ejecting:
            return AppStrings.dvdStatusEjecting
        case .failed:
            return AppStrings.ripFailedTitle
        case .canceled:
            return AppStrings.ripStopped
        }
    }

    /// The words under the progress bar.
    var progressCaption: String? {
        switch phase {
        case .ripping(let progress):
            guard let remainingTime = progress.remainingTime else { return nil }
            return AppStrings.remainingTime(remainingTime)
        case .stopping:
            return AppStrings.ripStopping
        case .idle, .ready, .preflighting, .completed, .ejecting, .failed, .canceled:
            return nil
        }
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

    private var hasRippedDVD: Bool {
        guard hasSelectedDVD, case .completed = phase else { return false }
        return true
    }

    var canEjectCompletedDVD: Bool {
        hasRippedDVD && selectedDVD?.isEjectable == true
    }

    var commandAvailability: RipCommandAvailability {
        RipCommandAvailability(
            canChooseDVD: !isUsingDVD,
            canRip: hasSelectedDVD && !isUsingDVD && !hasRippedDVD,
            canStop: isEncoding && !isStopping,
            canEject: canEjectCompletedDVD,
            canRevealOutput: movieURL != nil,
            canRevealLog: logFileURL != nil
        )
    }

    mutating func selectDVD(_ dvd: DVDVolume) {
        selectedDVD = dvd
        movieURL = nil
        movieHasMissingParts = false
        phase = .ready
    }

    /// The disc is gone, but the last rip's movie and log can still be shown, and so can
    /// what went wrong with it.
    mutating func removeDVD() {
        guard hasSelectedDVD else { return }
        guard !isUsingDVD else {
            isDVDGone = true
            return
        }

        selectedDVD = nil
        isDVDGone = false
        if case .ready = phase {
            phase = .idle
        }
    }

    mutating func clearDVDSelection() {
        self = RipLifecycleState()
    }

    /// Counts the rip as under way before anything is created or launched for it,
    /// so quitting asks first and the disc can't be changed.
    mutating func beginPreflight() {
        guard hasSelectedDVD else { return }
        movieURL = nil
        movieHasMissingParts = false
        phase = .preflighting
    }

    /// Nothing started after all, so the window shows again what it did before.
    mutating func undoPreflight(restoring earlier: RipLifecycleState) {
        let wentAway = isDVDGone
        self = earlier
        if wentAway {
            removeDVD()
        }
    }

    mutating func beginEncoding() {
        guard case .preflighting = phase else { return }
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

    /// The disc can be ejected again, if it's still there.
    mutating func markEjectFailed(message: String) {
        guard case .ejecting = phase else { return }
        stopUsingDVD(as: .completed(ejectFailureMessage: message))
    }

    mutating func markCompleted(hasMissingParts: Bool) {
        guard isEncoding else { return }
        movieHasMissingParts = hasMissingParts
        stopUsingDVD(as: .completed(ejectFailureMessage: nil))
    }

    mutating func markFailed(message: String) {
        endRip(as: .failed(message: message))
    }

    mutating func markCanceled() {
        endRip(as: .canceled)
    }

    private mutating func endRip(as phase: Phase) {
        guard isEncoding else { return }
        stopUsingDVD(as: phase)
    }

    private mutating func stopUsingDVD(as phase: Phase) {
        self.phase = phase
        if isDVDGone {
            removeDVD()
        }
    }
}
