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
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true)
        var state = RipLifecycleState()

        #expect(!state.hasSelectedDVD)
        #expect(state.selectedDVDName == nil)

        state.selectDVD(dvd)
        #expect(state.commandAvailability.canRip)
        #expect(state.hasSelectedDVD)
        #expect(state.selectedDVDName == "MOVIE")

        state.beginPreflight()
        #expect(state.commandAvailability.canStop)

        state.beginEncoding()
        #expect(state.commandAvailability.canStop)

        state.markCompleted(hasMissingParts: false)
        #expect(state.commandAvailability.canEject)
    }

    /// HandBrake can keep printing after it's told to stop, which mustn't make it
    /// look as if the rip goes on.
    @Test func stoppingLastsUntilTheRipEnds() {
        var state = RipLifecycleState()
        state.beginStopping()
        #expect(!state.isStopping)

        state.selectDVD(DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true))
        state.beginPreflight()
        state.beginStopping()
        state.beginEncoding()
        #expect(state.isStopping)
        state.markCanceled()
        #expect(!state.isStopping)

        state.beginPreflight()
        state.beginEncoding()
        state.updateProgress(RipProgress(value: 0.4))
        state.beginStopping()
        state.updateProgress(RipProgress(value: 0.5))
        #expect(state.isStopping)
        #expect(state.isEncoding)
        #expect(state.progress.value == 0.4)
        #expect(!state.commandAvailability.canStop)
        #expect(!state.commandAvailability.canRip)

        // It may have finished just before.
        state.markCompleted(hasMissingParts: false)
        #expect(!state.isStopping)
        #expect(state.commandAvailability.canEject)
    }

    /// VoiceOver reads the name and the progress from their own places.
    @Test func spokenStatusSaysOnlyWhatTheDiscIsDoing() {
        var state = RipLifecycleState()
        #expect(state.spokenStatus == "No DVD selected")

        state.selectDVD(DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true))
        #expect(state.spokenStatus == "Ready to rip")
        state.beginPreflight()
        #expect(state.spokenStatus == "Starting")
        #expect(state.progressCaption == nil)
        state.beginEncoding()
        #expect(state.progressCaption == nil)
        state.updateProgress(RipProgress(value: 0.5, remainingTime: 60))
        #expect(state.spokenStatus == "Ripping")
        #expect(state.progressCaption == AppStrings.remainingTime(60))

        var stopped = state
        stopped.beginStopping()
        #expect(stopped.spokenStatus == "Stopping…")
        // The window leaves a caption that repeats the status out of what VoiceOver reads.
        #expect(stopped.progressCaption == stopped.spokenStatus)
        stopped.markCanceled()
        #expect(stopped.spokenStatus == "Rip stopped.")
        var failed = state
        failed.markFailed(message: "Failed")
        #expect(failed.spokenStatus == "Rip Failed")
        var cut = state
        cut.markCompleted(hasMissingParts: true)
        #expect(cut.spokenStatus == "Some of the DVD Could Not Be Read")

        state.markCompleted(hasMissingParts: false)
        #expect(state.spokenStatus == "Rip Complete")
        state.beginEjecting()
        #expect(state.spokenStatus == "Ejecting")
    }

    @Test func onlyAFailedRipHasAFailureMessage() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true)
        var state = RipLifecycleState()
        #expect(state.failureMessage == nil)

        state.selectDVD(dvd)
        state.beginPreflight()
        #expect(state.failureMessage == nil)
        state.markFailed(message: "The output folder does not exist.")
        #expect(state.failureMessage == "The output folder does not exist.")

        // Trying again clears it, and stopping or finishing isn't a failure.
        state.beginPreflight()
        #expect(state.failureMessage == nil)
        state.markCanceled()
        #expect(state.failureMessage == nil)
        state.beginPreflight()
        state.markCompleted(hasMissingParts: false)
        #expect(state.failureMessage == nil)
    }

    @Test func onlyADiscThatStayedInHasAnEjectFailureMessage() {
        var state = RipLifecycleState()
        state.selectDVD(DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true))
        state.beginPreflight()
        state.markCompleted(hasMissingParts: false)
        #expect(state.ejectFailureMessage == nil)

        state.beginEjecting()
        state.markEjectFailed(message: "The disc is in use.")
        #expect(state.ejectFailureMessage == "The disc is in use.")
        #expect(state.failureMessage == nil)
        #expect(state.commandAvailability.canEject)

        state.beginEjecting()
        #expect(state.ejectFailureMessage == nil)
    }

    /// What went wrong stays readable, or its alert would never be shown.
    @Test func aDiscThatGoesAwayInUseIsLetGoWhenThatEnds() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true)
        var state = RipLifecycleState()
        state.selectDVD(dvd)
        let stateBefore = state
        state.beginPreflight()
        state.removeDVD()
        #expect(state.hasSelectedDVD)

        var notStarted = state
        notStarted.undoPreflight(restoring: stateBefore)
        #expect(!notStarted.hasSelectedDVD)
        #expect(notStarted.spokenStatus == "No DVD selected")

        var failed = state
        failed.markFailed(message: "Failed")
        #expect(!failed.hasSelectedDVD)
        #expect(failed.failureMessage == "Failed")
        #expect(!failed.commandAvailability.canRip)
        // The next disc has nothing to do with it.
        failed.selectDVD(dvd)
        failed.beginPreflight()
        failed.markCanceled()
        #expect(failed.commandAvailability.canRip)

        state.markCompleted(hasMissingParts: false)
        #expect(!state.commandAvailability.canEject)
    }

    @Test func aDiscThatGoesAwayWhileItIsEjectedCannotBeEjectedAgain() {
        var state = RipLifecycleState()
        state.selectDVD(DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true))
        state.beginPreflight()
        state.markCompleted(hasMissingParts: false)
        state.beginEjecting()
        state.removeDVD()
        state.markEjectFailed(message: "The drive did not answer.")

        #expect(state.ejectFailureMessage == "The drive did not answer.")
        #expect(!state.commandAvailability.canEject)
        #expect(state.commandAvailability.canChooseDVD)
    }

    @Test func missingPartsAreForgottenWithTheMovieTheyAreMissingFrom() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true)
        var state = RipLifecycleState()
        state.selectDVD(dvd)
        state.beginPreflight()
        state.markCompleted(hasMissingParts: true)

        // The movie is no more whole after a failed eject.
        state.beginEjecting()
        state.markEjectFailed(message: "The disc is in use.")
        #expect(state.movieHasMissingParts)

        // Nor is it once the disc is gone.
        var removed = state
        removed.removeDVD()
        #expect(removed.movieHasMissingParts)

        var nextRip = state
        nextRip.beginPreflight()
        #expect(!nextRip.movieHasMissingParts)
        state.selectDVD(dvd)
        #expect(!state.movieHasMissingParts)
    }

    @Test func commandAvailabilityFollowsPhaseAndURLs() {
        let dvd = DVDVolume(id: "/Volumes/MOVIE", name: "MOVIE", path: "/Volumes/MOVIE", isEjectable: true)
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

        state.beginEncoding()
        #expect(state.commandAvailability.canRip == false)
        #expect(state.commandAvailability.canStop == true)
        #expect(state.commandAvailability.canEject == false)

        state.markCompleted(hasMissingParts: false)
        #expect(state.commandAvailability.canRip == false)
        #expect(state.commandAvailability.canStop == false)
        #expect(state.commandAvailability.canEject == true)
        #expect(state.commandAvailability.canRevealOutput)

        state.selectDVD(dvd)
        #expect(!state.commandAvailability.canRevealOutput)
        #expect(state.commandAvailability.canRevealLog)
    }
}
