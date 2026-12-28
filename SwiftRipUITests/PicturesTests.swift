//
//  PicturesTests.swift
//  SwiftRipUITests
//

import AppKit
import XCTest

/// Pictures of the main window and of each Settings page, kept with the results, so that
/// someone can look for text that's cut off and for colors that don't fit.
final class PicturesTests: RipTestCase {
    private static let languages = ["en", "de", "es", "fr", "it", "ja", "ko", "nl", "pt-BR", "ru", "zh-Hans", "zh-Hant"]

    @MainActor
    func testEveryPageInEveryLanguage() throws {
        for language in Self.languages {
            try keepPictures(in: language, named: language)
        }
    }

    /// SwiftRip has no setting of its own for this. It follows the Mac, so the whole Mac is
    /// dark until the test ends.
    @MainActor
    func testEveryPageInTheDark() throws {
        let appearance = XCUIDevice.shared.appearance
        addTeardownBlock { await MainActor.run { XCUIDevice.shared.appearance = appearance } }
        XCUIDevice.shared.appearance = .dark
        try keepPictures(in: "en", named: "dark", isDark: true)
    }

    @MainActor
    private func keepPictures(in language: String, named name: String, isDark: Bool = false) throws {
        let app = try XCUIApplication.launchSwiftRip(arguments: ["-AppleLanguages", "(\(language))"])
        XCTAssertTrue(app.element("chooseDVDToolbarButton").waitForExistence(timeout: 10), language)
        let mainWindow = app.windows.firstMatch
        keepPicture(of: mainWindow, named: "\(name) Main")
        if isDark {
            XCTAssertLessThan(try brightness(of: mainWindow), 0.5, "The main window isn't dark.")
        }

        for (page, control) in [
            ("Files", "filenameFormatPicker"),
            ("Completion", "completionSoundPicker"),
            ("Updates", "automaticUpdateChecksToggle")
        ] {
            app.showSettings(try Self.translation(of: page, to: language))
            XCTAssertTrue(app.element(control).waitForExistence(timeout: 5), "\(language) \(page)")
            let settingsWindow = app.windows.containing(.any, identifier: control).firstMatch
            keepPicture(of: settingsWindow, named: "\(name) \(page)")
            if isDark {
                XCTAssertLessThan(try brightness(of: settingsWindow), 0.5, "\(page) isn't dark.")
            }
        }
        app.terminate()
    }

    /// From 0, black, to 1, white, just inside the window's left edge, where there's only background.
    @MainActor
    private func brightness(of window: XCUIElement) throws -> CGFloat {
        let picture = try XCTUnwrap(NSBitmapImageRep(data: window.screenshot().pngRepresentation))
        let color = picture.colorAt(x: picture.pixelsWide / 50, y: picture.pixelsHigh / 2)
        return try XCTUnwrap(color?.usingColorSpace(.sRGB)).brightnessComponent
    }

    /// The tested app's own words for this English text.
    private static func translation(of text: String, to language: String) throws -> String {
        guard language != "en" else { return text }
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "SwiftRip.app")
        let words = try XCTUnwrap(Bundle(url: app.appending(path: "Contents/Resources/\(language).lproj")), language)
        return words.localizedString(forKey: text, value: nil, table: nil)
    }
}
