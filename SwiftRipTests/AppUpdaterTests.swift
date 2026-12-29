//
//  AppUpdaterTests.swift
//  SwiftRipTests
//

import Foundation
import Observation
import Sparkle
import Testing
@testable import SwiftRip

/// These use a Sparkle that's never started, for an app with settings of its own. So they
/// look for no update, and change nothing for SwiftRip.
@MainActor
struct AppUpdaterTests {
    private static let savedChoiceKey = "SUEnableAutomaticChecks"
    private let userDefaults: TestUserDefaults
    private let updater: SPUUpdater

    init() throws {
        userDefaults = try TestUserDefaults.make()

        let appURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(UUID().uuidString).app", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: appURL) }
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        try FileManager.default.createDirectory(at: contentsURL, withIntermediateDirectories: true)
        let info = ["CFBundleIdentifier": userDefaults.suiteName, "CFBundleName": "Updated App"]
        try PropertyListEncoder().encode(info).write(to: contentsURL.appendingPathComponent("Info.plist"))

        let app = try #require(Bundle(url: appURL))
        #expect(app.bundleIdentifier == userDefaults.suiteName)
        updater = SPUUpdater(
            hostBundle: app,
            applicationBundle: .main,
            userDriver: SPUStandardUserDriver(hostBundle: app, delegate: nil),
            delegate: nil
        )
    }

    /// Sparkle asks its own question for as long as no choice is saved.
    @Test func showingTheSwitchSavesNoChoice() {
        #expect(!AppUpdater(updater).checksAutomatically)
        #expect(userDefaults.object(forKey: Self.savedChoiceKey) == nil)
    }

    @Test func theSwitchSetsSparklesOwnChoice() {
        let appUpdater = AppUpdater(updater)

        appUpdater.checksAutomatically = true
        #expect(updater.automaticallyChecksForUpdates)
        #expect(userDefaults.object(forKey: Self.savedChoiceKey) as? Bool == true)

        appUpdater.checksAutomatically = false
        #expect(!updater.automaticallyChecksForUpdates)
        #expect(userDefaults.object(forKey: Self.savedChoiceKey) as? Bool == false)
    }

    /// Sparkle's question can be answered while Settings is open.
    @Test(.timeLimit(.minutes(1)))
    func theSwitchFollowsAnAnswerToSparkle() async {
        let appUpdater = AppUpdater(updater)

        await waitForTheSwitch(of: appUpdater) {
            updater.automaticallyChecksForUpdates = true
        }

        #expect(appUpdater.checksAutomatically)
    }

    /// A change from outside the app can arrive on any thread.
    @Test(.timeLimit(.minutes(1)))
    func theSwitchFollowsAChangeFromAnotherThread() async {
        let appUpdater = AppUpdater(updater)
        let suiteName = userDefaults.suiteName
        let key = Self.savedChoiceKey

        await waitForTheSwitch(of: appUpdater) {
            Task.detached { UserDefaults(suiteName: suiteName)?.set(true, forKey: key) }
        }

        #expect(appUpdater.checksAutomatically)
    }

    /// Makes a change and waits until the switch hears of it. If it never does, the test's
    /// time limit ends the wait.
    private func waitForTheSwitch(of appUpdater: AppUpdater, toFollow change: () -> Void) async {
        let (changes, hasChanged) = AsyncStream<Void>.makeStream()
        withObservationTracking {
            _ = appUpdater.checksAutomatically
        } onChange: {
            hasChanged.yield()
        }
        change()
        for await _ in changes { return }
    }

    @Test func noCheckIsOfferedBeforeSparkleHasStarted() {
        #expect(!AppUpdater(updater).canCheckForUpdates)
    }
}
