//
//  UserPreferences.swift
//  SwiftRip
//

import Foundation

/// The user's choices, starting from what SwiftRip does before there are any.
struct UserPreferences: Equatable, Sendable {
    var completionSound: CompletionSound = .glass
    var isCompletionNotificationEnabled = true
    var shouldRevealCompletedFile = true
    var shouldAutoEjectAfterSuccessfulRip = false
    var outputFilenameFormat: OutputFilenameFormat = .titleCase
    var usageNoticeAcknowledgedVersion = 0
}

struct UserPreferencesStore {
    private static let completionSoundKey = "completionSound"
    private static let completionNotificationEnabledKey = "completionNotificationEnabled"
    private static let revealCompletedFileKey = "revealCompletedFile"
    private static let autoEjectAfterSuccessfulRipKey = "autoEjectAfterSuccessfulRip"
    private static let outputFilenameFormatKey = "outputFilenameFormat"
    private static let usageNoticeAcknowledgedVersionKey = "usageNoticeAcknowledgedVersion"

    let userDefaults: UserDefaults

    /// Keeps the default for anything that isn't saved, or that this version can't read.
    func load() -> UserPreferences {
        var preferences = UserPreferences()
        load(Self.completionSoundKey, into: &preferences.completionSound)
        load(Self.completionNotificationEnabledKey, into: &preferences.isCompletionNotificationEnabled)
        load(Self.revealCompletedFileKey, into: &preferences.shouldRevealCompletedFile)
        load(Self.autoEjectAfterSuccessfulRipKey, into: &preferences.shouldAutoEjectAfterSuccessfulRip)
        load(Self.outputFilenameFormatKey, into: &preferences.outputFilenameFormat)
        load(Self.usageNoticeAcknowledgedVersionKey, into: &preferences.usageNoticeAcknowledgedVersion)
        return preferences
    }

    func save(_ preferences: UserPreferences) {
        userDefaults.set(preferences.completionSound.rawValue, forKey: Self.completionSoundKey)
        userDefaults.set(preferences.isCompletionNotificationEnabled, forKey: Self.completionNotificationEnabledKey)
        userDefaults.set(preferences.shouldRevealCompletedFile, forKey: Self.revealCompletedFileKey)
        userDefaults.set(preferences.shouldAutoEjectAfterSuccessfulRip, forKey: Self.autoEjectAfterSuccessfulRipKey)
        userDefaults.set(preferences.outputFilenameFormat.rawValue, forKey: Self.outputFilenameFormatKey)
        userDefaults.set(preferences.usageNoticeAcknowledgedVersion, forKey: Self.usageNoticeAcknowledgedVersionKey)
    }

    private func load(_ key: String, into value: inout Bool) {
        value = userDefaults.object(forKey: key) as? Bool ?? value
    }

    private func load(_ key: String, into value: inout Int) {
        value = userDefaults.object(forKey: key) as? Int ?? value
    }

    private func load<Value: RawRepresentable>(_ key: String, into value: inout Value) where Value.RawValue == String {
        guard let rawValue = userDefaults.string(forKey: key), let saved = Value(rawValue: rawValue) else { return }
        value = saved
    }
}
