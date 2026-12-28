//
//  SwiftRipUITests.swift
//  SwiftRipUITests
//

import XCTest

final class SwiftRipUITests: RipTestCase {
    @MainActor
    func testAccessibilitySurfacesAndMenus() throws {
        // Most of this only looks, so one run can report everything that's missing.
        continueAfterFailure = true
        let app = try XCUIApplication.launchSwiftRip()

        XCTAssertTrue(app.element("chooseDVDToolbarButton").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("ripToolbarButton").exists)
        XCTAssertTrue(app.element("stopToolbarButton").exists)
        XCTAssertTrue(app.element("ejectToolbarButton").exists)
        XCTAssertTrue(app.element("dvdStatus").exists)
        XCTAssertTrue(app.element("dvdName").exists)

        app.showSettings("Files")
        XCTAssertTrue(app.element("Output Location:").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("Filename Format:").exists)
        XCTAssertTrue(app.buttons["Change…"].exists)

        app.showSettings("Completion")
        XCTAssertTrue(app.element("Sound:").waitForExistence(timeout: 5))
        XCTAssertTrue(app.element("Show notification when finished").exists)
        XCTAssertTrue(app.element("Reveal completed file in Finder").exists)
        XCTAssertTrue(app.element("Eject DVD after successful rip").exists)

        app.showSettings("Updates")
        XCTAssertTrue(app.element("automaticUpdateChecksToggle").waitForExistence(timeout: 5))

        app.typeKey("w", modifierFlags: .command)

        assertAppMenuExposesItem("About SwiftRip", in: app)
        XCTAssertTrue(app.menuItems["Check for Updates…"].isEnabled)
        app.typeKey(.escape, modifierFlags: [])

        openMenu("File", in: app)
        XCTAssertTrue(app.menuItems["Choose DVD…"].exists)
        app.typeKey(.escape, modifierFlags: [])

        openMenu("Rip", in: app)
        XCTAssertTrue(app.menuItems["Rip"].exists)
        XCTAssertTrue(app.menuItems["Stop"].exists)
        XCTAssertTrue(app.menuItems["Eject"].exists)
        XCTAssertTrue(app.menuItems["Reveal Output in Finder"].exists)
        XCTAssertTrue(app.menuItems["Reveal Log in Finder"].exists)
        app.typeKey(.escape, modifierFlags: [])
    }

    @MainActor
    func testFirstRunOutputPermissionPromptCanBeCanceled() throws {
        let app = try XCUIApplication.launchSwiftRip(environment: [
            "SWIFTRIP_FORCE_FIRST_RUN_OUTPUT_PROMPT": "1"
        ])

        let openPanel = app.element("open-panel")
        XCTAssertTrue(openPanel.buttons["Cancel"].waitForExistence(timeout: 5))

        openPanel.buttons["Cancel"].click()
        XCTAssertTrue(app.element("chooseDVDToolbarButton").waitForExistence(timeout: 5))
    }

    /// A new user agrees to use SwiftRip legally before choosing where to save.
    @MainActor
    func testUsageNoticeLeadsToTheOutputFolder() throws {
        let app = try XCUIApplication.launchSwiftRip(environment: [
            "SWIFTRIP_SUPPRESS_USAGE_NOTICE": "0",
            "SWIFTRIP_FORCE_FIRST_RUN_OUTPUT_PROMPT": "1"
        ])

        XCTAssertTrue(app.staticTexts["Use SwiftRip Responsibly"].waitForExistence(timeout: 5))
        let openPanel = app.element("open-panel")
        XCTAssertFalse(openPanel.exists)

        app.buttons["I Understand"].click()
        XCTAssertTrue(openPanel.buttons["Cancel"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Use SwiftRip Responsibly"].exists)
        openPanel.buttons["Cancel"].click()
    }

    @MainActor
    func testUsageNoticeCanQuit() throws {
        let app = try XCUIApplication.launchSwiftRip(environment: ["SWIFTRIP_SUPPRESS_USAGE_NOTICE": "0"])

        XCTAssertTrue(app.staticTexts["Use SwiftRip Responsibly"].waitForExistence(timeout: 5))
        app.buttons["Quit"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
    }

    @MainActor
    func testInvalidDVDSelectionShowsWarning() throws {
        let invalidDVDURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftRipUITests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: invalidDVDURL, withIntermediateDirectories: true)
        removeAfterTest(invalidDVDURL)

        let app = try XCUIApplication.launchSwiftRip()

        app.element("chooseDVDToolbarButton").click()
        chooseFolder(invalidDVDURL, confirmationButton: "Choose DVD", in: app)

        XCTAssertTrue(app.staticTexts["Not a Video DVD"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Choose a folder that contains a VIDEO_TS directory."].exists)
        app.buttons["OK"].click()
    }

    /// The sandbox lets SwiftRip use a chosen folder again only through the bookmark it saved.
    @MainActor
    func testRipsIntoTheChosenFolderAfterReopening() throws {
        let testFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftRipUITests-\(UUID().uuidString)", isDirectory: true)
        removeAfterTest(testFolder)
        let moviesFolder = testFolder.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: moviesFolder, withIntermediateDirectories: true)
        let dvdFolder = try makeDVDFolder(in: testFolder)
        let settings = ["SWIFTRIP_APP_SETTINGS_SUITE": "SwiftRipUITests.\(UUID().uuidString)"]

        var app = try XCUIApplication.launchSwiftRip(
            environment: settings.merging(["SWIFTRIP_FORCE_FIRST_RUN_OUTPUT_PROMPT": "1"]) { $1 }
        )
        XCTAssertTrue(app.sheets["open-panel"].waitForExistence(timeout: 5))
        chooseFolder(moviesFolder, confirmationButton: "Choose Output Folder", in: app)
        XCTAssertTrue(app.sheets["open-panel"].waitForNonExistence(timeout: 5))
        app.typeKey("q", modifierFlags: .command)
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))

        // Nothing keeps it from asking for a folder again, but it has one. A finished rip would
        // otherwise open Finder, and could ask to send notifications.
        app = try XCUIApplication.launchSwiftRip(
            environment: settings.merging(["SWIFTRIP_SUPPRESS_FIRST_RUN_OUTPUT_PROMPT": "0"]) { $1 },
            arguments: ["-completionNotificationEnabled", "<false/>", "-revealCompletedFile", "<false/>"]
        )
        app.element("chooseDVDToolbarButton").click()
        XCTAssertTrue(app.sheets["open-panel"].waitForExistence(timeout: 5))
        chooseFolder(dvdFolder, confirmationButton: "Choose DVD", in: app)
        XCTAssertTrue(app.sheets["open-panel"].waitForNonExistence(timeout: 5))
        app.element("ripToolbarButton").click()

        let ripCompletes = expectation(
            for: NSPredicate(format: "value == %@", "Rip Complete"),
            evaluatedWith: app.element("dvdStatus")
        )
        wait(for: [ripCompletes], timeout: 60)
        let movies = try FileManager.default.contentsOfDirectory(at: moviesFolder, includingPropertiesForKeys: nil)
        XCTAssertEqual(movies.map(\.lastPathComponent), ["Disc.m4v"])
    }

    @MainActor
    func testClosingTheWindowQuits() throws {
        let app = try XCUIApplication.launchSwiftRip()
        XCTAssertTrue(app.element("chooseDVDToolbarButton").waitForExistence(timeout: 5))

        app.typeKey("w", modifierFlags: .command)

        XCTAssertTrue(app.wait(for: .notRunning, timeout: 5))
    }

    /// SwiftUI opens these without the action that Xcode's accessibility check looks for, so
    /// `AccessibilityAuditTests` leaves them out.
    @MainActor
    func testPopUpMenusInSettingsChangeTheirSettings() throws {
        let app = try XCUIApplication.launchSwiftRip()

        app.showSettings("Files")
        choose("MOVIE_NAME.m4v", from: "filenameFormatPicker", in: app)

        app.showSettings("Completion")
        choose("None", from: "completionSoundPicker", in: app)
    }

    @MainActor
    private func choose(_ title: String, from identifier: String, in app: XCUIApplication) {
        let popUp = app.popUpButtons[identifier]
        XCTAssertTrue(popUp.waitForExistence(timeout: 5), identifier)
        XCTAssertNotEqual(popUp.value as? String, title)
        popUp.click()
        popUp.menuItems[title].click()
        let hasChanged = expectation(for: NSPredicate(format: "value == %@", title), evaluatedWith: popUp)
        wait(for: [hasChanged], timeout: 5)
    }

    /// What VoiceOver has to go on. How it sounds is for a person to hear.
    @MainActor
    func testVoiceOverIsToldWhatEachPartIs() throws {
        continueAfterFailure = true
        let app = try XCUIApplication.launchSwiftRip()

        let status = app.staticTexts["dvdStatus"]
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertEqual(status.label, "DVD status")
        XCTAssertEqual(status.value as? String, "No DVD selected")
        for (button, name) in [
            ("chooseDVDToolbarButton", "Choose DVD…"),
            ("ejectToolbarButton", "Eject"),
            ("ripToolbarButton", "Rip"),
            ("stopToolbarButton", "Stop")
        ] {
            XCTAssertEqual(app.element(button).label, name)
        }

        app.showSettings("Files")
        let location = app.element("outputDirectoryPathControl")
        XCTAssertTrue(location.waitForExistence(timeout: 5))
        XCTAssertEqual(location.label, "Output Location:")
        XCTAssertTrue((location.value as? String ?? "").hasPrefix("/"))
        XCTAssertEqual(app.popUpButtons["filenameFormatPicker"].label, "Filename Format:")
        XCTAssertEqual(app.popUpButtons["filenameFormatPicker"].value as? String, "Movie Name.m4v")

        app.showSettings("Completion")
        XCTAssertTrue(app.popUpButtons["completionSoundPicker"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.popUpButtons["completionSoundPicker"].label, "Sound:")
    }

    @MainActor
    private func assertAppMenuExposesItem(_ title: String, in app: XCUIApplication) {
        let menu = openMenu("SwiftRip", in: app)
        let menuItem = menu.menuItems[title]
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5))
    }
}
