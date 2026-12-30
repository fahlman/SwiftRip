//
//  RipTestCase.swift
//  SwiftRipUITests
//

import XCTest

/// What the screen tests share: stand-ins for DVDs, and the steps up to a rip.
class RipTestCase: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    /// An empty folder with a name no other window can have. It goes when the test ends, but
    /// not while macOS still has a disk image from it connected.
    func makeTestFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "SwiftRipUITests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { @MainActor in
            let connected = try DiskImage.connectedFiles(in: folder)
            guard connected.isEmpty else {
                throw DiskImageFailure("Still connected, so its folder was kept: \(connected.joined(separator: ", "))")
            }
            try? FileManager.default.removeItem(at: folder)
        }
        return folder
    }

    func makeFolder(_ name: String, in folder: URL) throws -> URL {
        let url = folder.appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func contents(of folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { !$0.hasPrefix(".") }
            .sorted()
    }

    /// Starts SwiftRip, and chooses where it saves and what it rips. It never asks to send
    /// notifications, because only a person may answer that.
    @MainActor
    func launchSwiftRip(
        savingIn moviesFolder: URL,
        ripping dvd: URL,
        showsMovieInFinder: Bool = false,
        ejectsDisc: Bool = false
    ) throws -> XCUIApplication {
        let app = try XCUIApplication.launchSwiftRip(
            environment: ["SWIFTRIP_FORCE_FIRST_RUN_OUTPUT_PROMPT": "1"],
            arguments: [
                "-completionNotificationEnabled", "<false/>",
                "-revealCompletedFile", showsMovieInFinder ? "<true/>" : "<false/>",
                "-autoEjectAfterSuccessfulRip", ejectsDisc ? "<true/>" : "<false/>"
            ]
        )
        XCTAssertTrue(app.sheets["open-panel"].waitForExistence(timeout: 10))
        chooseFolder(moviesFolder, confirmationButton: "Choose Output Folder", in: app)
        XCTAssertTrue(app.sheets["open-panel"].waitForNonExistence(timeout: 5))
        chooseDVD(dvd, in: app)
        return app
    }

    @MainActor
    func chooseDVD(_ dvd: URL, in app: XCUIApplication) {
        app.element("chooseDVDToolbarButton").click()
        XCTAssertTrue(app.sheets["open-panel"].waitForExistence(timeout: 5))
        chooseFolder(dvd, confirmationButton: "Choose DVD", in: app)
        XCTAssertTrue(app.sheets["open-panel"].waitForNonExistence(timeout: 5))
        waitForStatus("Ready to rip", in: app)
    }

    /// Waits until VoiceOver would say this about the disc.
    @MainActor
    func waitForStatus(_ status: String, in app: XCUIApplication, timeout: TimeInterval = 10) {
        let shown = app.element("dvdStatus")
        let isShown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", status), object: shown)
        let result = XCTWaiter().wait(for: [isShown], timeout: timeout)
        XCTAssertEqual(result, .completed, "Not \(status) but \(shown.value ?? "nothing"). Alert: \(alertText(in: app))")
    }

    /// All that an alert says, so that a failed test tells why.
    @MainActor
    private func alertText(in app: XCUIApplication) -> String {
        app.sheets.staticTexts.allElementsBoundByIndex
            .map { $0.value as? String ?? $0.label }
            .joined(separator: " ")
    }

    /// Waits for an alert with this title whose message has all these parts, and closes it.
    /// It looks only in the alert, because the main window's status can say the same words.
    /// Returns all that the alert said.
    @MainActor
    @discardableResult
    func dismissAlert(
        _ title: String,
        saying parts: [String],
        in app: XCUIApplication,
        timeout: TimeInterval = 30
    ) -> String {
        let alertTitle = app.sheets.staticTexts[title]
        XCTAssertTrue(
            alertTitle.waitForExistence(timeout: timeout),
            "No alert. The status is \(app.element("dvdStatus").value ?? "nothing")."
        )
        for part in parts {
            let text = app.sheets.staticTexts.matching(NSPredicate(format: "value CONTAINS %@ OR label CONTAINS %@", part, part))
            XCTAssertTrue(text.firstMatch.exists, "\(part) isn't in: \(alertText(in: app))")
        }
        let message = alertText(in: app)
        app.sheets.buttons["OK"].click()
        XCTAssertTrue(alertTitle.waitForNonExistence(timeout: 5))
        return message
    }

    /// Keeps a picture of a window with the results, even if the test passes, so that
    /// someone can look at it.
    @MainActor
    func keepPicture(of window: XCUIElement, named name: String) {
        let picture = XCTAttachment(screenshot: window.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }

    /// Whether the tested app's own HandBrakeCLI is running. An installed SwiftRip has another,
    /// so the whole path has to be the same. If macOS can't list the programs, this fails.
    ///
    /// A test that checks that it's gone has to see it running first.
    func isHandBrakeRunning() throws -> Bool {
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "SwiftRip.app")
        let programs = try runTool("/bin/ps", ["-axww", "-o", "comm="])
        return String(decoding: programs, as: UTF8.self)
            .split(separator: "\n")
            .contains { $0 == "\(app.path)/Contents/MacOS/HandBrakeCLI" }
    }

    /// A failure can end a test on the spot, without running its `defer`.
    func removeAfterTest(_ url: URL) {
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
    }

    /// Stands in for a DVD. HandBrake finds no DVD in it, so it rips the video beside `VIDEO_TS`.
    func makeDVDFolder(named name: String = "DISC", in folder: URL, withLongVideo isLong: Bool = false) throws -> URL {
        let dvdFolder = try makeDVDFolderWithoutMovie(named: name, in: folder)
        let videoURL = dvdFolder.appendingPathComponent("video.y4m")
        if isLong {
            try writeLongVideo(to: videoURL)
        } else {
            try writeShortVideo(to: videoURL, seconds: 12)
        }
        return dvdFolder
    }

    /// Plain gray. HandBrake skips anything under ten seconds.
    func writeShortVideo(to url: URL, seconds: Int) throws {
        let pixelCount = 160 * 120
        let frame = Data("FRAME\n".utf8) + Data(repeating: 128, count: pixelCount * 3 / 2)
        var video = Data("YUV4MPEG2 W160 H120 F10:1 Ip A1:1 C420jpeg\n".utf8)
        for _ in 0..<(seconds * 10) {
            video.append(frame)
        }
        try video.write(to: url)
    }

    /// SwiftRip takes it for a DVD, but every rip of it fails.
    func makeDVDFolderWithoutMovie(named name: String = "DISC", in folder: URL) throws -> URL {
        let dvdFolder = try makeFolder(name, in: folder)
        _ = try makeFolder("VIDEO_TS", in: dvdFolder)
        return dvdFolder
    }

    /// Nearly 17 minutes of video, so a test has time to act during the rip. Most of it is
    /// gaps in the file, which take no space and read as zeros, a plain green.
    ///
    /// HandBrake holds back the last 10 MB of the movie, so it can't notice a full or missing
    /// drive before the movie is bigger than that. Plain green hardly adds to it, so the first
    /// 1,500 frames have a band of noise at the top. Each row of noise is there twice, or
    /// HandBrake would take it for interlacing and smooth it out.
    ///
    /// The file has its full size before any frame is written. When it grew with each frame,
    /// that took most of a minute on GitHub's Mac, and so much of the disk for a while that
    /// macOS cleared caches and stopped the program that runs the tests.
    private func writeLongVideo(to url: URL) throws {
        let frameStart = Data("FRAME\n".utf8)
        let pictureLength = UInt64(1920 * 1080 * 3 / 2)
        try Data("YUV4MPEG2 W1920 H1080 F30:1 Ip A1:1 C420jpeg\n".utf8).write(to: url)

        let noise = try FileHandle(forReadingFrom: URL(filePath: "/dev/urandom"))
        defer { try? noise.close() }
        let file = try FileHandle(forWritingTo: url)
        defer { try? file.close() }
        let firstFrame = try file.seekToEnd()
        let frameLength = UInt64(frameStart.count) + pictureLength
        let frameCount: UInt64 = 30_000
        try file.truncate(atOffset: firstFrame + frameCount * frameLength)
        for frame in 0..<frameCount {
            var frameData = frameStart
            if frame < 1_500 {
                for _ in 0..<130 {
                    let row = try XCTUnwrap(try noise.read(upToCount: 1920))
                    frameData.append(row)
                    frameData.append(row)
                }
            }
            try file.seek(toOffset: firstFrame + frame * frameLength)
            try file.write(contentsOf: frameData)
        }
    }

    @MainActor
    func chooseFolder(_ url: URL, confirmationButton: String, in app: XCUIApplication) {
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
    @discardableResult
    func openMenu(_ title: String, in app: XCUIApplication) -> XCUIElement {
        let menu = app.menuBars.menuBarItems[title]
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        menu.click()
        return menu
    }
}
