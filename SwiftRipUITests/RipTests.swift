//
//  RipTests.swift
//  SwiftRipUITests
//

import XCTest

/// Rips of a folder that stands in for a DVD, with the real HandBrakeCLI.
final class RipTests: RipTestCase {
    @MainActor
    func testAFolderChosenInSettingsIsUsedForTheNextRip() throws {
        let testFolder = try makeTestFolder()
        let firstFolder = try makeFolder("First", in: testFolder)
        let secondFolder = try makeFolder("Second", in: testFolder)
        let app = try launchSwiftRip(savingIn: firstFolder, ripping: makeDVDFolder(in: testFolder))

        app.showSettings("Files")
        let location = app.element("outputDirectoryPathControl")
        XCTAssertTrue(location.waitForExistence(timeout: 5))
        XCTAssertTrue((location.value as? String ?? "").contains("/First"), "\(location.value ?? "nothing")")

        app.buttons["Change…"].click()
        XCTAssertTrue(app.sheets["open-panel"].waitForExistence(timeout: 5))
        chooseFolder(secondFolder, confirmationButton: "Change", in: app)
        XCTAssertTrue(app.sheets["open-panel"].waitForNonExistence(timeout: 5))
        let showsSecondFolder = expectation(for: NSPredicate(format: "value CONTAINS '/Second'"), evaluatedWith: location)
        wait(for: [showsSecondFolder], timeout: 5)
        app.typeKey("w", modifierFlags: .command)

        app.element("ripToolbarButton").click()
        waitForStatus("Rip Complete", in: app, timeout: 60)
        keepPicture(of: app.windows.firstMatch, named: "Rip Complete")

        XCTAssertEqual(try contents(of: firstFolder), [])
        XCTAssertEqual(try contents(of: secondFolder), ["Disc.m4v"])
        // Ejecting a folder would take out the drive it's on.
        XCTAssertFalse(app.element("ejectToolbarButton").isEnabled)
    }

    /// The movie grows in a folder of its own, so nobody takes it for a whole one.
    @MainActor
    func testStoppingLeavesNothingBehind() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: makeDVDFolder(in: testFolder, withLongVideo: true))
        app.element("ripToolbarButton").click()
        waitForStatus("Ripping", in: app, timeout: 30)
        keepPicture(of: app.windows.firstMatch, named: "Ripping")
        let duringRip = try contents(of: moviesFolder)
        XCTAssertEqual(duringRip.count, 1)
        XCTAssertTrue(duringRip.allSatisfy { $0.hasPrefix("SwiftRip-") }, "\(duringRip)")
        XCTAssertTrue(try isHandBrakeRunning())

        app.element("stopToolbarButton").click()
        waitForStatus("Rip stopped.", in: app)

        XCTAssertEqual(try contents(of: moviesFolder), [])
        XCTAssertFalse(try isHandBrakeRunning())
        XCTAssertTrue(app.element("ripToolbarButton").isEnabled)
    }

    @MainActor
    func testClosingTheWindowDuringARipAsksFirst() throws {
        try checkThatItAsksBeforeStopping(key: "w")
    }

    @MainActor
    func testQuittingDuringARipAsksFirst() throws {
        try checkThatItAsksBeforeStopping(key: "q")
    }

    /// SwiftRip must not leave HandBrake running, or half a movie behind.
    @MainActor
    private func checkThatItAsksBeforeStopping(key: String) throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: makeDVDFolder(in: testFolder, withLongVideo: true))
        app.element("ripToolbarButton").click()
        waitForStatus("Ripping", in: app, timeout: 30)

        app.typeKey(key, modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Stop Rip?"].waitForExistence(timeout: 5))
        app.sheets.buttons["Keep Ripping"].click()
        XCTAssertTrue(app.staticTexts["Stop Rip?"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.element("stopToolbarButton").isEnabled)

        app.typeKey(key, modifierFlags: .command)
        XCTAssertTrue(app.staticTexts["Stop Rip?"].waitForExistence(timeout: 5))
        app.sheets.buttons["Stop"].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
        XCTAssertEqual(try contents(of: moviesFolder), [])
        XCTAssertFalse(try isHandBrakeRunning())
    }

    @MainActor
    func testAFailedRipSaysWhyAndKeepsItsLog() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let emptyDVD = try makeFolder("DISC", in: testFolder)
        _ = try makeFolder("VIDEO_TS", in: emptyDVD)
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: emptyDVD)

        app.element("ripToolbarButton").click()
        dismissAlert("Rip Failed", saying: ["No movie was found on the DVD.", "Log saved to "], in: app)

        waitForStatus("Rip Failed", in: app)
        XCTAssertEqual(try contents(of: moviesFolder), [])
        openMenu("Rip", in: app)
        XCTAssertFalse(app.menuItems["Reveal Output in Finder"].isEnabled)
        app.menuItems["Reveal Log in Finder"].click()
        closeFinderWindow("SwiftRip", showing: "DISC-")
    }

    @MainActor
    func testShowsTheMovieAndTheLogInFinder() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies \(UUID().uuidString.prefix(6))", in: testFolder)
        let app = try launchSwiftRip(
            savingIn: moviesFolder,
            ripping: makeDVDFolder(in: testFolder),
            showsMovieInFinder: true
        )
        app.element("ripToolbarButton").click()

        waitForStatus("Rip Complete", in: app, timeout: 60)

        // Once by itself, as chosen in Settings, and once from the menu.
        closeFinderWindow(moviesFolder.lastPathComponent, showing: "Disc.m4v")
        app.activate()
        openMenu("Rip", in: app)
        app.menuItems["Reveal Output in Finder"].click()
        closeFinderWindow(moviesFolder.lastPathComponent, showing: "Disc.m4v")

        app.activate()
        openMenu("Rip", in: app)
        app.menuItems["Reveal Log in Finder"].click()
        closeFinderWindow("SwiftRip", showing: "DISC-")
    }

    /// Waits for Finder to show a file whose name begins this way, then closes that window.
    /// Other windows can have the same title, so only one with the file in it will do.
    @MainActor
    private func closeFinderWindow(_ title: String, showing fileName: String, timeout: TimeInterval = 10) {
        // Only text has a value that can be compared with a name. How Finder shows files is
        // up to the person whose Mac it is.
        let textField = XCUIElement.ElementType.textField.rawValue
        let staticText = XCUIElement.ElementType.staticText.rawValue
        let isFile = NSPredicate(
            format: """
            label BEGINSWITH %@ OR title BEGINSWITH %@ \
            OR ((elementType == \(textField) OR elementType == \(staticText)) AND value BEGINSWITH %@)
            """,
            fileName, fileName, fileName
        )
        let window = XCUIApplication(bundleIdentifier: "com.apple.finder")
            .windows.matching(identifier: title).containing(isFile).firstMatch
        XCTAssertTrue(window.waitForExistence(timeout: timeout), "\(title) with \(fileName)")
        // `XCUIIdentifierCloseWindow`, which Swift 6 doesn't let anyone read.
        window.buttons["_XCUI:CloseWindow"].click()
    }
}
