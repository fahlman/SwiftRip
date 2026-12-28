//
//  PicturesTests.swift
//  SwiftRipUITests
//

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

    /// SwiftRip follows the Mac, so this tells only SwiftRip that the Mac is dark.
    @MainActor
    func testEveryPageInTheDark() throws {
        try keepPictures(in: "en", named: "dark", arguments: ["-AppleInterfaceStyle", "Dark"])
    }

    @MainActor
    private func keepPictures(in language: String, named name: String, arguments: [String] = []) throws {
        let app = try XCUIApplication.launchSwiftRip(arguments: ["-AppleLanguages", "(\(language))"] + arguments)
        XCTAssertTrue(app.element("chooseDVDToolbarButton").waitForExistence(timeout: 10), language)
        keepPicture(of: app.windows.firstMatch, named: "\(name) Main")

        for (page, control) in [
            ("Files", "filenameFormatPicker"),
            ("Completion", "completionSoundPicker"),
            ("Updates", "automaticUpdateChecksToggle")
        ] {
            app.showSettings(try Self.translation(of: page, to: language))
            XCTAssertTrue(app.element(control).waitForExistence(timeout: 5), "\(language) \(page)")
            keepPicture(of: app.windows.containing(.any, identifier: control).firstMatch, named: "\(name) \(page)")
        }
        app.terminate()
    }

    /// The tested app's own words for this English text.
    private static func translation(of text: String, to language: String) throws -> String {
        guard language != "en" else { return text }
        let app = Bundle.main.bundleURL.deletingLastPathComponent().appending(path: "SwiftRip.app")
        let words = try XCTUnwrap(Bundle(url: app.appending(path: "Contents/Resources/\(language).lproj")), language)
        return words.localizedString(forKey: text, value: nil, table: nil)
    }
}
