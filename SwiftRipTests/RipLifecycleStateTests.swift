//
//  RipLifecycleStateTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

@MainActor
struct RipLifecycleStateTests {

    @Test func availableActionsFollowPhase() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE")
        var state = RipLifecycleState()

        #expect(!state.hasSelectedDVD)
        #expect(state.selectedDVDName == nil)

        state.selectDVD(dvd)
        #expect(state.commandAvailability.canRip)
        #expect(state.hasSelectedDVD)
        #expect(state.selectedDVDName == "MOVIE")

        state.beginPreflight()
        #expect(state.commandAvailability.canStop)

        state.beginEncoding(statusMessage: "Ripping")
        #expect(state.commandAvailability.canStop)

        state.markCompleted(statusMessage: "Done")
        #expect(state.commandAvailability.canEject)
    }

    @Test func onlyAFailedRipHasAFailureMessage() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE")
        var state = RipLifecycleState()
        #expect(state.failureMessage == nil)

        state.selectDVD(dvd)
        state.beginPreflight()
        #expect(state.failureMessage == nil)
        state.markFailed(statusMessage: "The output folder does not exist.")
        #expect(state.failureMessage == "The output folder does not exist.")

        // Trying again clears it, and stopping or finishing isn't a failure.
        state.beginPreflight()
        #expect(state.failureMessage == nil)
        state.markCanceled(statusMessage: "Stopped")
        #expect(state.failureMessage == nil)
        state.beginPreflight()
        state.markCompleted(statusMessage: "Done")
        #expect(state.failureMessage == nil)
    }

    @Test func commandAvailabilityFollowsPhaseAndURLs() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE")
        var state = RipLifecycleState()

        #expect(state.commandAvailability == RipCommandAvailability(
            canChooseDVD: true,
            canRip: false,
            canStop: false,
            canEject: false,
            canRevealOutput: false,
            canRevealLog: false
        ))

        state.selectDVD(dvd)
        #expect(state.commandAvailability == RipCommandAvailability(
            canChooseDVD: true,
            canRip: true,
            canStop: false,
            canEject: false,
            canRevealOutput: false,
            canRevealLog: false
        ))

        state.beginPreflight()
        state.logFileURL = URL(fileURLWithPath: "/tmp/Movie.log")
        #expect(state.commandAvailability == RipCommandAvailability(
            canChooseDVD: false,
            canRip: false,
            canStop: true,
            canEject: false,
            canRevealOutput: false,
            canRevealLog: true
        ))

        // There's nothing to reveal until the rip has a file of its own.
        state.movieURL = URL(fileURLWithPath: "/tmp/Movie.m4v")
        #expect(state.commandAvailability.canRevealOutput)

        state.beginEncoding(statusMessage: "Ripping")
        #expect(state.commandAvailability.canRip == false)
        #expect(state.commandAvailability.canStop == true)
        #expect(state.commandAvailability.canEject == false)

        state.markCompleted(statusMessage: "Done")
        #expect(state.commandAvailability.canRip == false)
        #expect(state.commandAvailability.canStop == false)
        #expect(state.commandAvailability.canEject == true)
        #expect(state.commandAvailability.canRevealOutput)

        state.selectDVD(dvd)
        #expect(!state.commandAvailability.canRevealOutput)
        #expect(state.commandAvailability.canRevealLog)
    }
}
