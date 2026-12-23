//
//  AppSettings.swift
//  SwiftRip
//

import Foundation
import Observation

enum CompletionSound: String, CaseIterable, Identifiable, Sendable {
    case glass
    case ping
    case hero
    case none

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .glass:
            return AppStrings.completionSoundGlassTitle
        case .ping:
            return AppStrings.completionSoundPingTitle
        case .hero:
            return AppStrings.completionSoundHeroTitle
        case .none:
            return AppStrings.completionSoundNoneTitle
        }
    }

    var soundName: String? {
        switch self {
        case .glass:
            return "Glass"
        case .ping:
            return "Ping"
        case .hero:
            return "Hero"
        case .none:
            return nil
        }
    }
}

enum OutputFilenameFormat: String, CaseIterable, Identifiable, Sendable {
    case titleCase
    case originalName
    case datedTitleCase

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .titleCase:
            return AppStrings.filenameFormatTitleCaseTitle
        case .originalName:
            return AppStrings.filenameFormatOriginalNameTitle
        case .datedTitleCase:
            return AppStrings.filenameFormatDatedTitleCaseTitle
        }
    }
}

struct OutputFilenameFormatter: Sendable {
    private static let movieFileExtension = "m4v"

    private let dateProvider: @Sendable () -> Date

    init(dateProvider: @escaping @Sendable () -> Date) {
        self.dateProvider = dateProvider
    }

    func outputName(for dvdName: String, format: OutputFilenameFormat) -> String {
        let baseName: String
        switch format {
        case .titleCase:
            baseName = titleCasedDVDName(dvdName)
        case .originalName:
            baseName = dvdName
        case .datedTitleCase:
            baseName = "\(titleCasedDVDName(dvdName)) - \(FileNameDate.day(dateProvider()))"
        }

        return "\(baseName).\(Self.movieFileExtension)"
    }

    private func titleCasedDVDName(_ name: String) -> String {
        name
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }
}

@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()
    static let currentUsageNoticeVersion = 1

    /// The folder to show: the chosen one, or Movies while there's none to use.
    /// A rip saves in the folder it opens with `startAccessingOutputDirectory()`.
    var outputDirectoryURL: URL {
        availableOutputDirectoryURL ?? moviesDirectoryURL
    }
    /// Whether a folder is chosen, even if it can't be found now.
    private(set) var hasChosenOutputDirectory: Bool
    var completionSound: CompletionSound {
        get { preferences.completionSound }
        set { updatePreferences { $0.completionSound = newValue } }
    }
    var isCompletionNotificationEnabled: Bool {
        get { preferences.isCompletionNotificationEnabled }
        set { updatePreferences { $0.isCompletionNotificationEnabled = newValue } }
    }
    var shouldRevealCompletedFile: Bool {
        get { preferences.shouldRevealCompletedFile }
        set { updatePreferences { $0.shouldRevealCompletedFile = newValue } }
    }
    var shouldAutoEjectAfterSuccessfulRip: Bool {
        get { preferences.shouldAutoEjectAfterSuccessfulRip }
        set { updatePreferences { $0.shouldAutoEjectAfterSuccessfulRip = newValue } }
    }
    var outputFilenameFormat: OutputFilenameFormat {
        get { preferences.outputFilenameFormat }
        set { updatePreferences { $0.outputFilenameFormat = newValue } }
    }
    var hasAcknowledgedCurrentUsageNotice: Bool {
        preferences.usageNoticeAcknowledgedVersion >= Self.currentUsageNoticeVersion
    }

    @ObservationIgnored
    private let preferencesStore: UserPreferencesStore
    @ObservationIgnored
    private let outputDirectoryBookmarkStore: OutputDirectoryBookmarkStore
    @ObservationIgnored
    private let moviesDirectoryURL: URL
    private var availableOutputDirectoryURL: URL?
    /// Numbers each look for the folder, so that one ending late can't undo a newer one
    /// or a newer choice.
    @ObservationIgnored
    private var latestLook = 0
    private var preferences: UserPreferences

    convenience init() {
        if
            let suiteName = LaunchSwitches.current.settingsSuiteName,
            let userDefaults = UserDefaults(suiteName: suiteName) {
            self.init(userDefaults: userDefaults, fileManager: .default)
            return
        }

        self.init(userDefaults: .standard, fileManager: .default)
    }

    init(
        userDefaults: UserDefaults,
        fileManager: FileManager,
        bookmarks: any DirectoryBookmarking = SecurityScopedBookmarks(),
        accessProvider: any SecurityScopedResourceAccessProviding = DefaultSecurityScopedResourceAccessProvider()
    ) {
        self.preferencesStore = UserPreferencesStore(userDefaults: userDefaults)
        self.outputDirectoryBookmarkStore = OutputDirectoryBookmarkStore(
            userDefaults: userDefaults,
            bookmarks: bookmarks,
            accessProvider: accessProvider
        )
        self.moviesDirectoryURL = Self.defaultMoviesDirectory(using: fileManager)
        self.preferences = preferencesStore.load()
        self.hasChosenOutputDirectory = outputDirectoryBookmarkStore.hasDirectory
    }

    /// Whether there's no folder to use, as far as was last looked. A rip doesn't
    /// rely on this: it asks if it can't open the folder.
    var needsOutputDirectoryPermission: Bool {
        availableOutputDirectoryURL == nil
    }

    /// Looks for the chosen folder. Until this returns, Movies is shown.
    func findOutputDirectory() async {
        let look = beginLook()
        let url = await outputDirectoryBookmarkStore.findDirectory()
        endLook(look, found: url)
    }

    func setOutputDirectory(_ url: URL) throws {
        try outputDirectoryBookmarkStore.setDirectory(url)
        hasChosenOutputDirectory = true
        endLook(beginLook(), found: url)
    }

    func resetOutputDirectoryToMovies() {
        outputDirectoryBookmarkStore.forgetDirectory()
        hasChosenOutputDirectory = false
        endLook(beginLook(), found: nil)
    }

    /// Opens the folder that's chosen now for a rip, or returns nil if there's none or
    /// it can't be opened. Either way it updates the folder shown, since a drive can
    /// come and go while SwiftRip is open. A folder chosen meanwhile stays the one
    /// shown, and is for the next rip.
    func startAccessingOutputDirectory() async -> (any SecurityScopedResourceAccess)? {
        let look = beginLook()
        let access = await outputDirectoryBookmarkStore.startAccessingDirectory()
        endLook(look, found: access?.url)
        return access
    }

    private func beginLook() -> Int {
        latestLook += 1
        return latestLook
    }

    private func endLook(_ look: Int, found url: URL?) {
        guard look == latestLook else { return }
        availableOutputDirectoryURL = url
    }

    func acknowledgeCurrentUsageNotice() {
        updatePreferences { $0.usageNoticeAcknowledgedVersion = Self.currentUsageNoticeVersion }
    }

    static func defaultMoviesDirectory(using fileManager: FileManager) -> URL {
        OutputDirectoryBookmarkStore.defaultMoviesDirectory(using: fileManager)
    }

    private func updatePreferences(_ update: (inout UserPreferences) -> Void) {
        update(&preferences)
        preferencesStore.save(preferences)
    }
}
