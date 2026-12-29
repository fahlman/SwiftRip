//
//  AppStrings.swift
//  SwiftRip
//

import Foundation

enum AppStrings {
    nonisolated static let chooseDVDTitle = String(localized: "Choose DVD…")
    nonisolated static let chooseDVDPrompt = String(localized: "Choose DVD")
    nonisolated static let chooseDVDToolbarLabel = String(localized: "DVD")
    nonisolated static let ripTitle = String(localized: "Rip")
    nonisolated static let stopTitle = String(localized: "Stop")
    nonisolated static let ejectTitle = String(localized: "Eject")
    nonisolated static let ripMenuTitle = String(localized: "Rip")
    nonisolated static let checkForUpdatesTitle = String(localized: "Check for Updates…")
    nonisolated static let revealOutputTitle = String(localized: "Reveal Output in Finder")
    nonisolated static let revealLogTitle = String(localized: "Reveal Log in Finder")
    nonisolated static let noValidDVDTitle = String(localized: "No valid DVD")
    nonisolated static let invalidDVDSelectionTitle = String(localized: "Not a Video DVD")
    nonisolated static let ripCompleteNotificationTitle = String(localized: "Rip Complete")
    nonisolated static let missingPartsTitle = String(localized: "Some of the DVD Could Not Be Read")
    nonisolated static let ripFailedTitle = String(localized: "Rip Failed")
    nonisolated static let noMovieFound = String(localized: "No movie was found on the DVD. It may no longer be in the drive.")
    nonisolated static let unreadableDVD = String(localized: "The DVD could not be read. It may be dirty, scratched or no longer in the drive.")
    nonisolated static let outputDriveFull = String(localized: "The output drive is full. Free up some space, then try again.")
    nonisolated static let ripNotCompleted = String(localized: "The rip could not be completed.")
    nonisolated static let ejectFailedTitle = String(localized: "Could Not Eject DVD")
    nonisolated static let ejectFailedDVDInUse = String(localized: "The DVD is in use. Close any app that is using it, then eject it again.")
    nonisolated static let stopRipConfirmationTitle = String(localized: "Stop Rip?")
    nonisolated static let stopRipConfirmationMessage = String(localized: "Stopping now will terminate HandBrakeCLI and delete the incomplete output file.")
    nonisolated static let keepRippingTitle = String(localized: "Keep Ripping")
    nonisolated static let dvdStatusAccessibilityLabel = String(localized: "DVD status")
    nonisolated static let dvdStatusNoDVD = String(localized: "No DVD selected")
    nonisolated static let dvdStatusReady = String(localized: "Ready to rip")
    nonisolated static let dvdStatusStarting = String(localized: "Starting")
    nonisolated static let dvdStatusRipping = String(localized: "Ripping")
    nonisolated static let dvdStatusEjecting = String(localized: "Ejecting")
    nonisolated static let progressAccessibilityLabel = String(localized: "Rip progress")
    nonisolated static let showLicensesTitle = String(localized: "Show Licenses")
    nonisolated static let versionUnknown = String(localized: "Version unknown")
    nonisolated static let settingsFilesTitle = String(localized: "Files")
    nonisolated static let settingsOutputLocationTitle = String(localized: "Output Location:")
    nonisolated static let settingsChangeTitle = String(localized: "Change…")
    nonisolated static let settingsResetTitle = String(localized: "Reset")
    nonisolated static let settingsOKTitle = String(localized: "OK")
    nonisolated static let settingsChangePrompt = String(localized: "Change")
    nonisolated static let chooseOutputFolderPrompt = String(localized: "Choose Output Folder")
    nonisolated static let outputFolderPermissionMessage = String(localized: "SwiftRip needs permission to save ripped movies outside its app container. Choose Movies or another output folder.")
    nonisolated static let outputFolderPermissionFailedTitle = String(localized: "Could Not Use Output Folder")
    nonisolated static let dvdNoLongerAvailable = String(localized: "The DVD is no longer available. Insert it and choose it again.")
    nonisolated static let outputDirectoryMissing = String(localized: "The output folder does not exist.")
    nonisolated static let outputDirectoryNotFolder = String(localized: "The output location is not a folder.")
    nonisolated static let firstRunOutputFolderMessage = String(localized: "Choose where SwiftRip should save ripped movies. You can change this later in Settings.")
    nonisolated static let usageNoticeTitle = String(localized: "Use SwiftRip Responsibly")
    nonisolated static let usageNoticeMessage = String(localized: "SwiftRip is intended for personal backup or archival use of DVDs you own or otherwise have the legal right to copy. Laws vary by location. You are responsible for using SwiftRip legally.")
    nonisolated static let usageNoticeAcknowledgeTitle = String(localized: "I Understand")
    nonisolated static let quitTitle = String(localized: "Quit")
    nonisolated static let settingsCompletionTitle = String(localized: "Completion")
    nonisolated static let settingsCompletionSoundTitle = String(localized: "Sound:")
    nonisolated static let settingsNotificationTitle = String(localized: "Show notification when finished")
    nonisolated static let settingsRevealCompletedFileTitle = String(localized: "Reveal completed file in Finder")
    nonisolated static let settingsAutoEjectTitle = String(localized: "Eject DVD after successful rip")
    nonisolated static let settingsUpdatesTitle = String(localized: "Updates")
    nonisolated static let settingsAutomaticUpdateChecksTitle = String(localized: "Check for updates automatically")
    nonisolated static let settingsAutomaticUpdateChecksDetail = String(localized: "Look for a new version of \(RipConfiguration.appName) once a day.")
    nonisolated static let settingsFilenameFormatTitle = String(localized: "Filename Format:")
    nonisolated static let completionSoundGlassTitle = String(localized: "Glass")
    nonisolated static let completionSoundPingTitle = String(localized: "Ping")
    nonisolated static let completionSoundHeroTitle = String(localized: "Hero")
    nonisolated static let completionSoundNoneTitle = String(localized: "None")
    nonisolated static let filenameFormatTitleCaseTitle = String(localized: "Movie Name.m4v")
    nonisolated static let filenameFormatOriginalNameTitle = String(localized: "MOVIE_NAME.m4v")
    nonisolated static let filenameFormatDatedTitleCaseTitle = String(localized: "Movie Name - YYYY-MM-DD.m4v")
    nonisolated static let ripLogOutcomeCompleted = String(localized: "Completed")
    nonisolated static let ripLogOutcomeFailed = String(localized: "Failed")
    nonisolated static let ripLogOutcomeCanceled = String(localized: "Canceled")
    nonisolated static let ripLogOutcomePreflightFailed = String(localized: "Preflight failed")
    nonisolated static let ripLogFallbackDVDName = String(localized: "DVD")
    nonisolated static let ripLogRipStoppedByUser = String(localized: "Rip stopped by user.")
    nonisolated static let ripNotificationCompletionErrorPrefix = String(localized: "Could not show completion notification")
    nonisolated static let ripNotificationFailureErrorPrefix = String(localized: "Could not show failure notification")

    nonisolated static func build(_ build: String) -> String {
        String(localized: "Build \(build)")
    }

    nonisolated static func chooseVideoTSFolder(directoryName: String) -> String {
        String(localized: "Choose a folder that contains a \(directoryName) directory.")
    }

    private static let remainingTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    static func remainingTime(_ remainingTime: TimeInterval) -> String {
        let now = Date()
        return remainingTimeFormatter.localizedString(
            for: Date(timeInterval: remainingTime, since: now),
            relativeTo: now
        )
    }

    nonisolated static func percentComplete(_ percent: Int) -> String {
        String(localized: "\(percent, specifier: "%d") percent")
    }

    nonisolated static func ripCompleteNotificationBody(fileName: String) -> String {
        String(localized: "Saved \(fileName)")
    }

    nonisolated static func missingParts(fileName: String) -> String {
        String(localized: "\(fileName) was saved, but parts of the movie are missing. Clean the DVD, then rip it again.")
    }

    nonisolated static let ripStopping = String(localized: "Stopping…")
    nonisolated static let ripStopped = String(localized: "Rip stopped.")

    nonisolated static func missingHandBrakeCLI(path: String) -> String {
        String(localized: "\(RipConfiguration.handBrakeCLIExecutableName) was not found at \(path).")
    }

    nonisolated static func missingLibdvdcss(path: String) -> String {
        String(localized: "\(RipConfiguration.libdvdcssLibraryName) was not found at \(path).")
    }

    nonisolated static func missingPreset(appName: String, path: String) -> String {
        String(localized: "\(appName) preset was not found at \(path).")
    }

    nonisolated static func logSaved(to logPath: String) -> String {
        String(localized: "Log saved to \(logPath).")
    }

    nonisolated static func couldNotWriteLog(_ errorDescription: String) -> String {
        String(localized: "Could not write log: \(errorDescription)")
    }

    nonisolated static func outputDirectoryNotWritable(_ path: String, errorDescription: String) -> String {
        String(localized: "SwiftRip cannot write to \(path). \(errorDescription)")
    }

    nonisolated static func outputFileMissing(_ path: String) -> String {
        String(localized: "HandBrakeCLI finished, but no output file was created at \(path).")
    }

    nonisolated static func outputFileEmpty(_ path: String) -> String {
        String(localized: "HandBrakeCLI finished, but the output file at \(path) is empty.")
    }

    nonisolated static func outputFileIsFolder(_ path: String) -> String {
        String(localized: "HandBrakeCLI finished, but \(path) is a folder instead of a movie file.")
    }

    nonisolated static func outputFileNotReadable(_ path: String, errorDescription: String) -> String {
        String(localized: "SwiftRip could not verify the output file at \(path). \(errorDescription)")
    }

    nonisolated static func movieNotMoved(path: String, errorDescription: String) -> String {
        String(localized: "SwiftRip could not move the movie to the output folder. Look for it at \(path). \(errorDescription)")
    }

    /// A file's name, without its extension.
    nonisolated static func incompleteMovieName(_ movieName: String) -> String {
        String(localized: "\(movieName) (incomplete)")
    }

    nonisolated static func incompleteMovieKept(fileName: String) -> String {
        String(localized: "The incomplete movie was saved as \(fileName).")
    }

    nonisolated static func incompleteMovieNotDeleted(path: String, errorDescription: String) -> String {
        String(localized: "SwiftRip could not delete the incomplete movie. Look for it at \(path). \(errorDescription)")
    }

    nonisolated static func workingFolderNotRemoved(path: String, errorDescription: String) -> String {
        String(localized: "SwiftRip could not remove its folder at \(path). \(errorDescription)")
    }

    nonisolated static func ripLogTitle(appName: String) -> String {
        String(localized: "\(appName) Log")
    }

    nonisolated static func ripLogApp(appName: String, version: String) -> String {
        String(localized: "App: \(appName) \(version)")
    }

    nonisolated static func ripLogStarted(_ startedAt: String) -> String {
        String(localized: "Started: \(startedAt)")
    }

    nonisolated static func ripLogDVD(_ dvdName: String) -> String {
        String(localized: "DVD: \(dvdName)")
    }

    nonisolated static func ripLogInput(_ path: String) -> String {
        String(localized: "Input: \(path)")
    }

    nonisolated static func ripLogOutput(_ path: String) -> String {
        String(localized: "Output: \(path)")
    }

    nonisolated static func ripLogHandBrakeCLI(_ path: String) -> String {
        String(localized: "HandBrakeCLI: \(path)")
    }

    nonisolated static func ripLogLibdvdcss(_ path: String) -> String {
        String(localized: "libdvdcss: \(path)")
    }

    nonisolated static func ripLogPreset(_ path: String) -> String {
        String(localized: "Preset: \(path)")
    }

    nonisolated static func ripLogCommand(executablePath: String, arguments: String) -> String {
        String(localized: "Command: \(executablePath) \(arguments)")
    }

    /// Logs keep one number format, whatever the Mac's region.
    private nonisolated static let logLocale = Locale(identifier: "en_US_POSIX")

    nonisolated static func ripLogExitCode(_ exitCode: Int32) -> String {
        String(localized: "Exit code: \(exitCode, specifier: "%d")", locale: logLocale)
    }

    nonisolated static func ripLogOutcome(_ outcome: String) -> String {
        String(localized: "Outcome: \(outcome)")
    }

    nonisolated static func ripLogFinished(_ finishedAt: String) -> String {
        String(localized: "Finished: \(finishedAt)")
    }

    nonisolated static func ripLogElapsed(_ elapsed: String) -> String {
        String(localized: "Elapsed: \(elapsed)")
    }

    nonisolated static func ripLogElapsedSeconds(_ seconds: Double) -> String {
        String(localized: "\(seconds, specifier: "%.2f") seconds", locale: logLocale)
    }

    nonisolated static func ripLogSelectedDVD(_ dvdName: String) -> String {
        String(localized: "\(RipConfiguration.appName): Selected DVD: \(dvdName)")
    }

    nonisolated static func ripLogOutputFile(_ path: String) -> String {
        String(localized: "\(RipConfiguration.appName): Output file: \(path)")
    }

    nonisolated static func ripLogStartedRipping(_ dvdName: String) -> String {
        String(localized: "\(RipConfiguration.appName): Started ripping \(dvdName)")
    }

    nonisolated static func ripLogCompletedOutputProtected(_ path: String) -> String {
        String(localized: "Completed output protected from cancellation cleanup: \(path)")
    }

    nonisolated static func ripLogOutputPreserved(_ path: String) -> String {
        String(localized: "Output preserved for inspection: \(path)")
    }

    nonisolated static func ripLogRipCompletedSuccessfully() -> String {
        String(localized: "\(RipConfiguration.appName): Rip completed successfully")
    }

    nonisolated static func ripLogRipFailedOutputPreserved() -> String {
        String(localized: "\(RipConfiguration.appName): Rip failed; output preserved for inspection")
    }

    nonisolated static func ripLogOutputValidationFailed() -> String {
        String(localized: "\(RipConfiguration.appName): Output validation failed")
    }

    nonisolated static func ripLogDeletedIncompleteOutputFile(_ path: String) -> String {
        String(localized: "Deleted incomplete output file: \(path)")
    }

    nonisolated static func ripLogUserRequestedStop() -> String {
        String(localized: "\(RipConfiguration.appName): User requested stop")
    }

    nonisolated static func handBrakeLaunchFailed(_ errorDescription: String) -> String {
        String(localized: "Failed to launch HandBrakeCLI: \(errorDescription)")
    }

    nonisolated static func handBrakeOutputReadFailed(_ errorDescription: String) -> String {
        String(localized: "Could not read HandBrakeCLI output: \(errorDescription)")
    }
}
