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
        let outputURL = URL(fileURLWithPath: "/tmp/Movie.m4v")
        var state = RipLifecycleState()

        #expect(!state.hasSelectedDVD)
        #expect(state.selectedDVDName == nil)

        state.selectDVD(dvd, outputURL: outputURL, statusMessage: "Ready")
        #expect(state.commandAvailability.canRip)
        #expect(state.hasSelectedDVD)
        #expect(state.selectedDVDName == "MOVIE")

        state.beginPreflight(outputURL: outputURL)
        #expect(state.commandAvailability.canStop)

        state.beginEncoding(statusMessage: "Ripping")
        #expect(state.commandAvailability.canStop)

        state.markCompleted(statusMessage: "Done")
        #expect(state.commandAvailability.canEject)
    }

    @Test func onlyAFailedRipHasAFailureMessage() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE")
        let outputURL = URL(fileURLWithPath: "/tmp/Movie.m4v")
        var state = RipLifecycleState()
        #expect(state.failureMessage == nil)

        state.selectDVD(dvd, outputURL: outputURL, statusMessage: "Ready")
        state.beginPreflight(outputURL: outputURL)
        #expect(state.failureMessage == nil)
        state.markFailed(statusMessage: "The output folder does not exist.")
        #expect(state.failureMessage == "The output folder does not exist.")

        // Trying again clears it, and stopping or finishing isn't a failure.
        state.beginPreflight(outputURL: outputURL)
        #expect(state.failureMessage == nil)
        state.markCanceled(statusMessage: "Stopped")
        #expect(state.failureMessage == nil)
        state.beginPreflight(outputURL: outputURL)
        state.markCompleted(statusMessage: "Done")
        #expect(state.failureMessage == nil)
    }

    @Test func commandAvailabilityFollowsPhaseAndURLs() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE")
        let outputURL = URL(fileURLWithPath: "/tmp/Movie.m4v")
        var state = RipLifecycleState()

        #expect(state.commandAvailability == RipCommandAvailability(
            canChooseDVD: true,
            canRip: false,
            canStop: false,
            canEject: false,
            canRevealOutput: false,
            canRevealLog: false
        ))

        state.selectDVD(dvd, outputURL: outputURL, statusMessage: "Ready")
        #expect(state.commandAvailability == RipCommandAvailability(
            canChooseDVD: true,
            canRip: true,
            canStop: false,
            canEject: false,
            canRevealOutput: false,
            canRevealLog: false
        ))

        state.beginPreflight(outputURL: outputURL)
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
        state.movieURL = outputURL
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

        state.selectDVD(dvd, outputURL: outputURL, statusMessage: "Ready")
        #expect(!state.commandAvailability.canRevealOutput)
        #expect(state.commandAvailability.canRevealLog)
    }
}
