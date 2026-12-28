//
//  SwiftRipUITests.swift
//  SwiftRipUITests
//

import XCTest

final class SwiftRipUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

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

        // Otherwise a finished rip opens Finder and can ask to send notifications.
        app = try XCUIApplication.launchSwiftRip(
            environment: settings,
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

    /// SwiftRip must not leave HandBrake running, or half a movie behind.
    @MainActor
    func testClosingTheWindowDuringARipAsksFirst() throws {
        let testFolder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftRipUITests-\(UUID().uuidString)", isDirectory: true)
        removeAfterTest(testFolder)
        let moviesFolder = testFolder.appendingPathComponent("Movies", isDirectory: true)
        try FileManager.default.createDirectory(at: moviesFolder, withIntermediateDirectories: true)
        let dvdFolder = try makeDVDFolder(in: testFolder, withLongVideo: true)

        let app = try XCUIApplication.launchSwiftRip(environment: ["SWIFTRIP_FORCE_FIRST_RUN_OUTPUT_PROMPT": "1"])
        XCTAssertTrue(app.sheets["open-panel"].waitForExistence(timeout: 5))
        chooseFolder(moviesFolder, confirmationButton: "Choose Output Folder", in: app)
        XCTAssertTrue(app.sheets["open-panel"].waitForNonExistence(timeout: 5))
        app.element("chooseDVDToolbarButton").click()
        XCTAssertTrue(app.sheets["open-panel"].waitForExistence(timeout: 5))
        chooseFolder(dvdFolder, confirmationButton: "Choose DVD", in: app)
        XCTAssertTrue(app.sheets["open-panel"].waitForNonExistence(timeout: 5))
        app.element("ripToolbarButton").click()
        let ripIsUnderWay = expectation(
            for: NSPredicate(format: "value == %@", "Ripping"),
            evaluatedWith: app.element("dvdStatus")
        )
        wait(for: [ripIsUnderWay], timeout: 30)

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Stop Rip?"].waitForExistence(timeout: 5))
        app.sheets.buttons["Keep Ripping"].click()
        XCTAssertTrue(app.staticTexts["Stop Rip?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.element("stopToolbarButton").isEnabled)

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Stop Rip?"].waitForExistence(timeout: 5))
        app.sheets.buttons["Stop"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: moviesFolder.path), [])
    }

    /// A failure can end a test on the spot, without running its `defer`.
    private func removeAfterTest(_ url: URL) {
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    }

    /// Stands in for a DVD. HandBrake finds no DVD in it, so it rips the video beside `VIDEO_TS`.
    private func makeDVDFolder(in folder: URL, withLongVideo isLong: Bool = false) throws -> URL {
        let dvdFolder = folder.appendingPathComponent("DISC", isDirectory: true)
        try FileManager.default.createDirectory(
            at: dvdFolder.appendingPathComponent("VIDEO_TS", isDirectory: true),
            withIntermediateDirectories: true
        )

        let videoURL = dvdFolder.appendingPathComponent("video.y4m")
        if isLong {
            try writeLongVideo(to: videoURL)
        } else {
            // Twelve seconds of plain gray, because HandBrake skips anything under ten.
            let pixelCount = 160 * 120
            let frame = Data("FRAME\n".utf8) + Data(repeating: 128, count: pixelCount * 3 / 2)
            var video = Data("YUV4MPEG2 W160 H120 F10:1 Ip A1:1 C420jpeg\n".utf8)
            for _ in 0..<120 {
                video.append(frame)
            }
            try video.write(to: videoURL)
        }
        return dvdFolder
    }

    /// Nearly 17 minutes of video, so a test has time to act during the rip. Only each
    /// frame's first bytes are written. The rest are gaps in the file that take no space
    /// and read as zeros, a plain green.
    ///
    /// The file has its full size before any frame is written. When it grew with each frame,
    /// that took most of a minute on GitHub's Mac, and so much of the disk for a while that
    /// macOS cleared caches and stopped the program that runs the tests.
    private func writeLongVideo(to url: URL) throws {
        let frameStart = Data("FRAME\n".utf8)
        let pictureLength = UInt64(1920 * 1080 * 3 / 2)
        try Data("YUV4MPEG2 W1920 H1080 F30:1 Ip A1:1 C420jpeg\n".utf8).write(to: url)

        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        let firstFrame = try file.seekToEnd()
        let frameLength = UInt64(frameStart.count) + pictureLength
        let frameCount: UInt64 = 30_000
        try file.truncate(atOffset: firstFrame + frameCount * frameLength)
        for frame in 0..<frameCount {
            try file.seek(toOffset: firstFrame + frame * frameLength)
            try file.write(contentsOf: frameStart)
        }
    }

    @MainActor
    private func chooseFolder(_ url: URL, confirmationButton: String, in app: XCUIApplication) {
        app.typeKey("g", modifierFlags: [.command, .shift])

        let goToFolderSheet = app.sheets.firstMatch
        XCTAssertTrue(goToFolderSheet.waitForExistence(timeout: 5))

        let destinationField = firstExistingTextInput(in: goToFolderSheet)
        XCTAssertTrue(destinationField.waitForExistence(timeout: 5))
        destinationField.typeText(url.path)
        app.typeKey(.return, modifierFlags: [])

        let openPanel = app.sheets["open-panel"]
        XCTAssertTrue(openPanel.waitForExistence(timeout: 5))

        XCTAssertTrue(openPanel.buttons[confirmationButton].waitForExistence(timeout: 5))
        openPanel.buttons[confirmationButton].click()
    }

    @MainActor
    private func firstExistingTextInput(in element: XCUIElement) -> XCUIElement {
        let textField = element.textFields.firstMatch
        if textField.exists || textField.waitForExistence(timeout: 1) {
            return textField
        }

        return element.comboBoxes.firstMatch
    }

    @MainActor
    private func assertAppMenuExposesItem(_ title: String, in app: XCUIApplication) {
        let menu = openMenu("SwiftRip", in: app)
        let menuItem = menu.menuItems[title]
        XCTAssertTrue(menuItem.waitForExistence(timeout: 5))
    }

    @MainActor
    @discardableResult
    private func openMenu(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let menu = app.menuBars.menuBarItems[title]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.click()
        return menu
    }
}
