//
//  AppStringsTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

struct AppStringsTests {

    @Test func formatsCoreStatusMessages() {
        #expect(AppStrings.initialStatusMessage == "Choose a DVD and output file to begin.")
        #expect(AppStrings.readyToRip("Movie") == "Ready to rip Movie.")
        #expect(AppStrings.ripping("Movie") == "Ripping Movie...")
        #expect(AppStrings.ripStopped == "Rip stopped.")
        #expect(AppStrings.ripMenuTitle == "Rip")
        #expect(AppStrings.checkForUpdatesTitle == "Check for Updates…")
        #expect(AppStrings.revealOutputTitle == "Reveal Output in Finder")
        #expect(AppStrings.revealLogTitle == "Reveal Log in Finder")
        #expect(AppStrings.invalidDVDSelectionTitle == "Not a Video DVD")
        #expect(AppStrings.chooseVideoTSFolder(directoryName: "VIDEO_TS") == "Choose a folder that contains a VIDEO_TS directory.")
        #expect(AppStrings.stopRipConfirmationTitle == "Stop Rip?")
        #expect(AppStrings.stopRipConfirmationMessage == "Stopping now will terminate HandBrakeCLI and delete the incomplete output file.")
        #expect(AppStrings.keepRippingTitle == "Keep Ripping")
        #expect(AppStrings.dvdStatusAccessibilityLabel == "DVD status")
        #expect(AppStrings.progressAccessibilityLabel == "Rip progress")
        #expect(AppStrings.percentComplete(42) == "42 percent")
    }

    @Test func formatsCompletionAndFailureMessages() {
        #expect(AppStrings.ripFailedTitle == "Rip Failed")
        #expect(AppStrings.ripFailedNotificationBody(fileName: "Movie.m4v", exitCode: 4) == "Movie.m4v failed with exit code 4.")
        #expect(AppStrings.done(outputPath: "/tmp/Movie.m4v") == "Done. Saved to /tmp/Movie.m4v.")
        #expect(AppStrings.handBrakeFailed(exitCode: 4) == "HandBrakeCLI failed with exit code 4.")
        #expect(AppStrings.logSaved(to: "/tmp/Movie.log") == "Log saved to /tmp/Movie.log.")
        #expect(AppStrings.couldNotWriteLog("Disk full.") == "Could not write log: Disk full.")
    }

    @Test func formatsBuildNumbers() {
        #expect(AppStrings.build("1") == "Build 1")
    }

    @Test func exposesSettingsLabels() {
        #expect(AppStrings.settingsFilesTitle == "Files")
        #expect(AppStrings.settingsOutputLocationTitle == "Output Location:")
        #expect(AppStrings.settingsChangeTitle == "Change…")
        #expect(AppStrings.settingsResetTitle == "Reset")
        #expect(AppStrings.settingsOKTitle == "OK")
        #expect(AppStrings.chooseOutputFolderPrompt == "Choose Output Folder")
        #expect(AppStrings.outputFolderPermissionFailedTitle == "Could Not Use Output Folder")
        #expect(AppStrings.outputDirectoryMissing == "The output folder does not exist.")
        #expect(AppStrings.outputDirectoryNotFolder == "The output location is not a folder.")
        #expect(AppStrings.outputFileMissing("/tmp/Movie.m4v") == "HandBrakeCLI finished, but no output file was created at /tmp/Movie.m4v.")
        #expect(AppStrings.outputFileEmpty("/tmp/Movie.m4v") == "HandBrakeCLI finished, but the output file at /tmp/Movie.m4v is empty.")
        #expect(AppStrings.usageNoticeTitle == "Use SwiftRip Responsibly")
        #expect(AppStrings.usageNoticeMessage.contains("personal backup or archival use"))
        #expect(AppStrings.usageNoticeAcknowledgeTitle == "I Understand")
        #expect(AppStrings.quitTitle == "Quit")
        #expect(AppStrings.settingsCompletionTitle == "Completion")
        #expect(AppStrings.settingsCompletionSoundTitle == "Sound:")
        #expect(AppStrings.settingsNotificationTitle == "Show notification when finished")
        #expect(AppStrings.settingsRevealCompletedFileTitle == "Reveal completed file in Finder")
        #expect(AppStrings.settingsAutoEjectTitle == "Eject DVD after successful rip")
        #expect(AppStrings.settingsFilenameFormatTitle == "Filename Format:")
        #expect(AppStrings.completionSoundNoneTitle == "None")
        #expect(AppStrings.filenameFormatDatedTitleCaseTitle == "Movie Name - YYYY-MM-DD.m4v")
    }

    @Test func formatsRipLogMessages() {
        #expect(AppStrings.ripLogOutcomeCompleted == "Completed")
        #expect(AppStrings.ripLogOutcomeFailed == "Failed")
        #expect(AppStrings.ripLogOutcomeCanceled == "Canceled")
        #expect(AppStrings.ripLogOutcomePreflightFailed == "Preflight failed")
        #expect(AppStrings.ripLogFallbackDVDName == "DVD")
        #expect(AppStrings.ripLogSelectedDVD("Movie") == "SwiftRip: Selected DVD: Movie")
        #expect(AppStrings.ripLogOutputFile("/tmp/Movie.m4v") == "SwiftRip: Output file: /tmp/Movie.m4v")
        #expect(AppStrings.ripLogStartedRipping("Movie") == "SwiftRip: Started ripping Movie")
        #expect(AppStrings.ripLogRipCompletedSuccessfully() == "SwiftRip: Rip completed successfully")
        #expect(
            AppStrings.ripLogCompletedOutputProtected("/tmp/Movie.m4v")
                == "Completed output protected from cancellation cleanup: /tmp/Movie.m4v"
        )
        #expect(AppStrings.ripLogRipFailedOutputPreserved() == "SwiftRip: Rip failed; output preserved for inspection")
        #expect(AppStrings.ripLogOutputPreserved("/tmp/Movie.m4v") == "Output preserved for inspection: /tmp/Movie.m4v")
        #expect(AppStrings.ripLogOutputValidationFailed() == "SwiftRip: Output validation failed")
        #expect(AppStrings.ripLogDeletedIncompleteOutputFile("/tmp/Movie.m4v") == "Deleted incomplete output file: /tmp/Movie.m4v")
        #expect(
            AppStrings.movieNotMoved(path: "/tmp/Movie.m4v", errorDescription: "Denied")
                == "SwiftRip could not move the movie to the output folder. Look for it at /tmp/Movie.m4v. Denied"
        )
        #expect(
            AppStrings.incompleteMovieNotDeleted(path: "/tmp/Movie.m4v", errorDescription: "Denied")
                == "SwiftRip could not delete the incomplete movie. Look for it at /tmp/Movie.m4v. Denied"
        )
        #expect(
            AppStrings.workingFolderNotRemoved(path: "/tmp/Rip", errorDescription: "Denied")
                == "SwiftRip could not remove its folder at /tmp/Rip. Denied"
        )
        #expect(AppStrings.ripLogUserRequestedStop() == "SwiftRip: User requested stop")
        #expect(AppStrings.ripLogRipStoppedByUser == "Rip stopped by user.")
    }

    @Test func formatsRipLogHeaderMessages() {
        #expect(AppStrings.ripLogTitle(appName: "SwiftRip") == "SwiftRip Log")
        #expect(AppStrings.ripLogApp(appName: "SwiftRip", version: "1.0") == "App: SwiftRip 1.0")
        #expect(AppStrings.ripLogStarted("2026-05-28T12:00:00Z") == "Started: 2026-05-28T12:00:00Z")
        #expect(AppStrings.ripLogDVD("Movie") == "DVD: Movie")
        #expect(AppStrings.ripLogInput("/Volumes/Movie") == "Input: /Volumes/Movie")
        #expect(AppStrings.ripLogOutput("/tmp/Movie.m4v") == "Output: /tmp/Movie.m4v")
        #expect(AppStrings.ripLogHandBrakeCLI("/App/HandBrakeCLI") == "HandBrakeCLI: /App/HandBrakeCLI")
        #expect(AppStrings.ripLogLibdvdcss("/App/libdvdcss.2.dylib") == "libdvdcss: /App/libdvdcss.2.dylib")
        #expect(AppStrings.ripLogPreset("/App/SwiftRip.json") == "Preset: /App/SwiftRip.json")
        #expect(
            AppStrings.ripLogCommand(executablePath: "/App/HandBrakeCLI", arguments: "-i /Volumes/Movie")
                == "Command: /App/HandBrakeCLI -i /Volumes/Movie"
        )
        #expect(AppStrings.ripLogExitCode(0) == "Exit code: 0")
        #expect(AppStrings.ripLogOutcome("Completed") == "Outcome: Completed")
        #expect(AppStrings.ripLogFinished("2026-05-28T12:00:00Z") == "Finished: 2026-05-28T12:00:00Z")
        #expect(AppStrings.ripLogElapsed("1.23 seconds") == "Elapsed: 1.23 seconds")
        #expect(AppStrings.ripLogElapsedSeconds(1.234) == "1.23 seconds")
    }

    @Test func formatsDiagnosticMessages() {
        #expect(AppStrings.handBrakeLaunchFailed("Denied") == "Failed to launch HandBrakeCLI: Denied")
        #expect(AppStrings.handBrakeOutputReadFailed("Closed") == "Could not read HandBrakeCLI output: Closed")
        #expect(AppStrings.ripNotificationCompletionErrorPrefix == "Could not show completion notification")
        #expect(AppStrings.ripNotificationFailureErrorPrefix == "Could not show failure notification")
    }
}
