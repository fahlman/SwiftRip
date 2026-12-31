//
//  RipTests.swift
//  SwiftRipUITests
//

import AppKit
import AVFoundation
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

    /// HandBrake takes each video beside `VIDEO_TS` for a title, in the order of their names. No
    /// menu says which one is the movie, so it has to pick the longest.
    @MainActor
    func testRipsTheMovieAndNotTheFirstTitle() async throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let disc = try makeDVDFolderWithoutMovie(in: testFolder)
        try writeShortVideo(to: disc.appending(path: "1 Trailer.y4m"), seconds: 12)
        try writeShortVideo(to: disc.appending(path: "2 Movie.y4m"), seconds: 30)
        try writeShortVideo(to: disc.appending(path: "3 Extra.y4m"), seconds: 12)
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: disc)

        app.element("ripToolbarButton").click()
        waitForStatus("Rip Complete", in: app, timeout: 60)

        XCTAssertEqual(try contents(of: moviesFolder), ["Disc.m4v"])
        let movie = AVURLAsset(url: moviesFolder.appending(path: "Disc.m4v"))
        let length = try await movie.load(.duration)
        XCTAssertEqual(length.seconds, 30, accuracy: 1)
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

        app.element("ripToolbarButton").click()
        let oldLog = try logName(in: dismissAlert("Rip Failed", saying: ["No movie was found on the DVD."], in: app))
        chooseFromRipMenu("Reveal Log in Finder", in: app)
        XCTAssertTrue(logs.selects(discName) { $0 == oldLog }, logs.report)

        let movies = FinderFolder(named: moviesFolder.lastPathComponent)
        app.activate()
        try chooseDVD(makeDVDFolder(named: discName, in: testFolder), in: app)
        app.element("ripToolbarButton").click()
        waitForStatus("Rip Complete", in: app, timeout: 60)
        let movie = try XCTUnwrap(contents(of: moviesFolder).first)

        // Once by itself, as chosen in Settings, and once from the menu. In between, the test
        // selects another file. So the movie is selected again only if the menu did it.
        XCTAssertTrue(movies.selects(movie) { $0 == movie }, movies.report)
        let otherFile = moviesFolder.appending(path: "Another file")
        try Data().write(to: otherFile)
        NSWorkspace.shared.activateFileViewerSelecting([otherFile])
        XCTAssertTrue(movies.selects("Another file") { $0 == "Another file" }, movies.report)
        XCTAssertEqual(movies.selectedFiles(beginningWith: movie), [])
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

/// Finder's windows of one folder, and what's selected in them. A test makes this before
/// SwiftRip shows the folder, because it remembers which windows Finder had open by then.
@MainActor
private struct FinderFolder {
    private static let finder = "com.apple.finder"

    private let name: String
    private let windows: XCUIElementQuery
    private let earlierWindows: [OpenWindow]?

    init(named name: String) {
        self.name = name
        windows = XCUIApplication(bundleIdentifier: Self.finder).windows.matching(identifier: name)
        earlierWindows = OpenWindow.all(of: Self.finder)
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

    /// Closes the window that the test made SwiftRip open, if this file is selected in it. If
    /// there's any doubt that the window is new, it stays open, because it could be anyone's.
    func closeOwnWindow(selecting file: String) {
        guard windows.count == 1,
              let window = try? windows.element.snapshot(),
              !selectedNames(beginningWith: file, in: window, isInSelection: false).isEmpty,
              OpenWindow.isNew(at: window.frame, among: OpenWindow.all(of: Self.finder), since: earlierWindows)
        else {
            XCTContext.runActivity(named: "Leave \(name) open in Finder, because it may not be this test's window") { _ in }
            return
        }
        // `XCUIIdentifierCloseWindow`, which Swift 6 doesn't let anyone read. If there are two
        // windows of the folder by now, this fails and closes neither.
        windows.element.buttons["_XCUI:CloseWindow"].click()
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
