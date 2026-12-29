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
        XCTAssertTrue(try isHandBrakeRunning())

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
        let discName = uniqueDiscName()
        let app = try launchSwiftRip(
            savingIn: moviesFolder,
            ripping: makeDVDFolderWithoutMovie(named: discName, in: testFolder)
        )
        let logs = FinderFolder(named: "SwiftRip")

        app.element("ripToolbarButton").click()
        let log = try logName(in: dismissAlert("Rip Failed", saying: ["No movie was found on the DVD."], in: app))
        XCTAssertTrue(log.hasPrefix("\(discName)-"), log)

        waitForStatus("Rip Failed", in: app)
        XCTAssertEqual(try contents(of: moviesFolder), [])
        openMenu("Rip", in: app)
        XCTAssertFalse(app.menuItems["Reveal Output in Finder"].isEnabled)
        app.menuItems["Reveal Log in Finder"].click()
        XCTAssertTrue(logs.selects(discName) { $0 == log }, logs.report)
        logs.closeOwnWindow(selecting: discName)
    }

    /// The log of an earlier rip stays selected in the open window until SwiftRip shows the new
    /// one. Finder lists the new log by itself, so only the selection proves that SwiftRip did.
    /// Both discs have the same name, so the logs' names differ only in the time.
    @MainActor
    func testShowsTheMovieAndTheLogInFinder() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies \(UUID().uuidString.prefix(6))", in: testFolder)
        let discName = uniqueDiscName()
        let app = try launchSwiftRip(
            savingIn: moviesFolder,
            ripping: makeDVDFolderWithoutMovie(named: discName, in: makeFolder("Empty", in: testFolder)),
            showsMovieInFinder: true
        )
        let logs = FinderFolder(named: "SwiftRip")
        let movies = FinderFolder(named: moviesFolder.lastPathComponent)

        app.element("ripToolbarButton").click()
        let oldLog = try logName(in: dismissAlert("Rip Failed", saying: ["No movie was found on the DVD."], in: app))
        chooseFromRipMenu("Reveal Log in Finder", in: app)
        XCTAssertTrue(logs.selects(discName) { $0 == oldLog }, logs.report)

        app.activate()
        try chooseDVD(makeDVDFolder(named: discName, in: testFolder), in: app)
        app.element("ripToolbarButton").click()
        waitForStatus("Rip Complete", in: app, timeout: 60)
        let movie = try XCTUnwrap(contents(of: moviesFolder).first)

        // Once by itself, as chosen in Settings, and once from the menu.
        XCTAssertTrue(movies.selects(movie) { $0 == movie }, movies.report)
        movies.closeOwnWindow(selecting: movie)
        chooseFromRipMenu("Reveal Output in Finder", in: app)
        XCTAssertTrue(movies.selects(movie) { $0 == movie }, movies.report)
        movies.closeOwnWindow(selecting: movie)

        XCTAssertEqual(logs.selectedFiles(beginningWith: discName), [oldLog])
        chooseFromRipMenu("Reveal Log in Finder", in: app)
        XCTAssertTrue(
            logs.selects(discName) { $0 != oldLog && $0.hasPrefix("\(discName)-") && $0.hasSuffix(".log") },
            logs.report
        )
        logs.closeOwnWindow(selecting: discName)
    }

    /// Only this test's files have it in their names.
    private func uniqueDiscName() -> String {
        "DISC\(UUID().uuidString.prefix(6))"
    }

    /// The name of the log that an alert says was saved.
    private func logName(in alert: String) throws -> String {
        let path = try XCTUnwrap(alert.firstMatch(of: /Log saved to (.+\.log)/)?.1, alert)
        return URL(filePath: String(path)).lastPathComponent
    }

    @MainActor
    private func chooseFromRipMenu(_ title: String, in app: XCUIApplication) {
        app.activate()
        openMenu("Rip", in: app)
        app.menuItems[title].click()
    }
}

/// Finder's windows of one folder, and what's selected in them.
@MainActor
private struct FinderFolder {
    private let windows: XCUIElementQuery
    /// How many were open before the test made SwiftRip show anything. Those belong to
    /// whoever uses the Mac, and they stay open.
    private let otherWindows: Int

    init(named name: String) {
        windows = XCUIApplication(bundleIdentifier: "com.apple.finder").windows.matching(identifier: name)
        otherWindows = windows.count
    }

    /// Waits until one file is selected whose name begins this way, and it's the right one.
    func selects(_ beginning: String, timeout: TimeInterval = 10, _ isRight: (String) -> Bool) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        repeat {
            let files = selectedFiles(beginningWith: beginning)
            if files.count == 1, files.allSatisfy(isRight) { return true }
        } while Date.now < deadline
        return false
    }

    func selectedFiles(beginningWith beginning: String) -> Set<String> {
        windows.allElementsBoundByIndex.reduce(into: Set()) { files, window in
            files.formUnion(selectedFiles(beginningWith: beginning, in: window))
        }
    }

    /// Closes the window that the test made SwiftRip open. If Finder used one that was open
    /// already, that isn't the test's to close.
    func closeOwnWindow(selecting beginning: String) {
        guard windows.count > otherWindows else { return }
        let window = windows.allElementsBoundByIndex.first { !selectedFiles(beginningWith: beginning, in: $0).isEmpty }
        // `XCUIIdentifierCloseWindow`, which Swift 6 doesn't let anyone read.
        window?.buttons["_XCUI:CloseWindow"].click()
    }

    /// All that's in the windows, so that a failed test tells why.
    var report: String {
        windows.allElementsBoundByIndex.map { $0.debugDescription }.joined(separator: "\n")
    }

    /// Reads the window all at once, so that nothing in it can change halfway. A window that
    /// closes meanwhile has no files.
    private func selectedFiles(beginningWith beginning: String, in window: XCUIElement) -> Set<String> {
        guard let everything = try? window.snapshot() else { return [] }
        return selectedNames(beginningWith: beginning, in: everything, isInSelection: false)
    }

    /// Finder can select a file's icon, or the row that its name is in. How it shows files is up
    /// to the person whose Mac it is.
    private func selectedNames(
        beginningWith beginning: String,
        in part: any XCUIElementSnapshot,
        isInSelection: Bool
    ) -> Set<String> {
        let isSelected = isInSelection || part.isSelected
        var names = Set<String>()
        for child in part.children {
            names.formUnion(selectedNames(beginningWith: beginning, in: child, isInSelection: isSelected))
        }
        if isSelected {
            let texts = [part.value as? String, part.title, part.label].compactMap(\.self)
            names.formUnion(texts.filter { $0.hasPrefix(beginning) })
        }
        return names
    }
}
