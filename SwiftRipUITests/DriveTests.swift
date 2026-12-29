//
//  DriveTests.swift
//  SwiftRipUITests
//

import XCTest

/// Discs and drives that are ejected, unplugged, in use or full. Disk images stand in for
/// them, so a real DVD drive still needs someone to try it.
final class DriveTests: RipTestCase {
    @MainActor
    func testEjectsTheDiscOnlyAfterASuccessfulRip() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let emptyDVD = try makeDVDFolderWithoutMovie(named: "Empty", in: testFolder)
        let badDisc = try connect(.disc(holding: emptyDVD, in: testFolder))
        let goodDisc = try connect(.disc(holding: makeDVDFolder(in: testFolder), in: testFolder))

        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: badDisc.volume, ejectsDisc: true)
        app.element("ripToolbarButton").click()
        dismissAlert("Rip Failed", saying: ["No movie was found on the DVD."], in: app)
        XCTAssertTrue(try badDisc.isConnected)
        XCTAssertFalse(app.element("ejectToolbarButton").isEnabled)

        try chooseDVD(goodDisc.volume, in: app)
        app.element("ripToolbarButton").click()
        waitForStatus("No DVD selected", in: app, timeout: 60)
        XCTAssertFalse(try goodDisc.isConnected)
        XCTAssertEqual(try contents(of: moviesFolder).count, 1)
    }

    @MainActor
    func testSaysWhyADiscInUseIsNotEjected() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let disc = try connect(.disc(holding: makeDVDFolder(in: testFolder), in: testFolder))
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: disc.volume)
        app.element("ripToolbarButton").click()
        waitForStatus("Rip Complete", in: app, timeout: 60)

        try disc.startUsing()
        app.element("ejectToolbarButton").click()
        dismissAlert("Could Not Eject DVD", saying: ["The DVD is in use."], in: app)
        XCTAssertTrue(try disc.isConnected)

        disc.stopUsing()
        app.element("ejectToolbarButton").click()
        waitForStatus("No DVD selected", in: app, timeout: 30)
        XCTAssertFalse(try disc.isConnected)
    }

    @MainActor
    func testNeverEjectsADriveForAFolderOnIt() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let driveContents = try makeFolder("Drive", in: testFolder)
        let dvdName = try makeDVDFolder(in: driveContents).lastPathComponent
        let drive = try connect(.drive(megabytes: 20, holding: driveContents, in: testFolder))
        let app = try launchSwiftRip(
            savingIn: moviesFolder,
            ripping: drive.volume.appending(path: dvdName, directoryHint: .isDirectory),
            ejectsDisc: true
        )

        app.element("ripToolbarButton").click()
        waitForStatus("Rip Complete", in: app, timeout: 60)

        XCTAssertFalse(app.element("ejectToolbarButton").isEnabled)
        XCTAssertTrue(try drive.isConnected)
    }

    @MainActor
    func testADiscEjectedElsewhereIsLetGo() throws {
        let testFolder = try makeTestFolder()
        let moviesFolder = try makeFolder("Movies", in: testFolder)
        let disc = try connect(.disc(holding: makeDVDFolder(in: testFolder), in: testFolder))
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: disc.volume)

        try disc.disconnect()

        waitForStatus("No DVD selected", in: app)
        XCTAssertFalse(app.element("ripToolbarButton").isEnabled)
    }

    /// The folder stays the user's choice while its drive is away.
    @MainActor
    func testAsksForAFolderOnlyWhileItsDriveIsAway() throws {
        let testFolder = try makeTestFolder()
        let (drive, moviesFolder) = try connectOutputDrive(megabytes: 20, in: testFolder)
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: makeDVDFolder(in: testFolder))

        try drive.disconnect()
        app.element("ripToolbarButton").click()
        let openPanel = app.sheets["open-panel"]
        XCTAssertTrue(openPanel.buttons["Cancel"].waitForExistence(timeout: 30))
        openPanel.buttons["Cancel"].click()
        XCTAssertTrue(openPanel.waitForNonExistence(timeout: 5))
        waitForStatus("Ready to rip", in: app)

        try drive.connect()
        app.element("ripToolbarButton").click()
        waitForStatus("Rip Complete", in: app, timeout: 60)
        app.showSettings("Files")
        let location = app.element("outputDirectoryPathControl")
        XCTAssertTrue(location.waitForExistence(timeout: 5))
        XCTAssertTrue(try (location.value as? String ?? "").hasPrefix(drive.volume.path))
    }

    /// The movie is many times as big as the drive.
    @MainActor
    func testAFullDriveIsNamedAndTheMovieIsKept() throws {
        let testFolder = try makeTestFolder()
        let (_, moviesFolder) = try connectOutputDrive(megabytes: 1, in: testFolder)
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: makeDVDFolder(in: testFolder, withLongVideo: true))

        app.element("ripToolbarButton").click()

        dismissAlert(
            "Rip Failed",
            saying: ["The output drive is full.", "The incomplete movie was saved as Disc (incomplete).m4v."],
            in: app,
            timeout: 300
        )
    }

    @MainActor
    func testLosingTheOutputDriveEndsTheRip() throws {
        let testFolder = try makeTestFolder()
        let (drive, moviesFolder) = try connectOutputDrive(megabytes: 50, in: testFolder)
        let app = try launchSwiftRip(savingIn: moviesFolder, ripping: makeDVDFolder(in: testFolder, withLongVideo: true))
        app.element("ripToolbarButton").click()
        waitForStatus("Ripping", in: app, timeout: 30)
        // It shows the time left once HandBrake is writing the movie.
        XCTAssertTrue(app.element("ripProgressCaption").waitForExistence(timeout: 60))
        XCTAssertTrue(try isHandBrakeRunning())

        try drive.disconnect(isUnplugged: true)

        dismissAlert("Rip Failed", saying: ["Look for it at "], in: app, timeout: 300)
        XCTAssertFalse(try isHandBrakeRunning())
        XCTAssertTrue(app.element("ripToolbarButton").isEnabled)
    }

    /// A drive with an empty folder for movies on it.
    @MainActor
    private func connectOutputDrive(megabytes: Int, in testFolder: URL) throws -> (DiskImage, moviesFolder: URL) {
        let contents = try makeFolder("Drive", in: testFolder)
        let folderName = try makeFolder("Movies", in: contents).lastPathComponent
        let drive = try connect(.drive(megabytes: megabytes, holding: contents, in: testFolder))
        return try (drive, drive.volume.appending(path: folderName, directoryHint: .isDirectory))
    }

    /// Connects it. It's taken out again when the test ends, however it ends, even if
    /// connecting it fails halfway.
    @MainActor
    private func connect(_ image: DiskImage) throws -> DiskImage {
        addTeardownBlock { @MainActor in try image.cleanUp() }
        try image.connect()
        return image
    }
}
