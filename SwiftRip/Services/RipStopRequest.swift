//
//  RipStopRequest.swift
//  SwiftRip
//

import Synchronization

/// Asks one rip to stop. The rip itself keeps going until HandBrake has exited,
/// so whoever waits for it knows nothing can still write to its output. It also carries
/// the news that the rip's disc is gone, up to the moment HandBrake is launched.
///
/// This isn't task cancellation, because a canceled `AsyncStream` ends at once,
/// while HandBrake may still be starting or finishing a write.
nonisolated final class RipStopRequest: Sendable {
    nonisolated private struct State {
        var isRequested = false
        var isDiscGone = false
        var handler: (@Sendable () -> Void)?
    }

    private let state = Mutex(State())

    var isRequested: Bool {
        state.withLock { $0.isRequested }
    }

    /// How the rip ends if HandBrake mustn't be launched any more. Whoever launches it
    /// asks right before. If the user chose to stop as well, that's what counts.
    var outcomeInsteadOfLaunch: HandBrakeOutcome? {
        state.withLock { state in
            if state.isRequested { return .stoppedBeforeLaunch }
            return state.isDiscGone ? .discGoneBeforeLaunch : nil
        }
    }

    /// Another disc can be in the same place soon, and nobody chose that one. If
    /// HandBrake is running already, it finds out by itself.
    func discDidGoAway() {
        state.withLock { $0.isDiscGone = true }
    }

    func request() {
        let handler = state.withLock { state in
            state.isRequested = true
            let handler = state.handler
            state.handler = nil
            return handler
        }
        handler?()
    }

    /// Sets what carries out the stop. It runs once: when the stop is requested,
    /// or now if it already was. So a stop can't fall between launching a process
    /// and being ready to end it.
    func onRequest(_ handler: @escaping @Sendable () -> Void) {
        let isRequested = state.withLock { state in
            if !state.isRequested {
                state.handler = handler
            }
            return state.isRequested
        }

        if isRequested {
            handler()
        }
    }
}
