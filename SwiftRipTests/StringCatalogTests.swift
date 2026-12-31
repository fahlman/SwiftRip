//
//  StringCatalogTests.swift
//  SwiftRipTests
//

import Foundation
import Testing

/// Checks the app's translated texts as they are in the source, for every language.
struct StringCatalogTests {
    private nonisolated static let languages = [
        "de", "en", "es", "fr", "it", "ja", "ko", "nl", "pt-BR", "ru", "zh-Hans", "zh-Hant"
    ]
    private static let resourcesURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("SwiftRip/Resources")

    @Test func holdsExactlyTheTextsTheAppUses() throws {
        let source = try String(
            contentsOf: Self.resourcesURL.appendingPathComponent("AppStrings.swift"),
            encoding: .utf8
        )
        let texts = source.matches(of: #/String\(localized: "((?:\\\((?:[^()"]|"[^"]*")*\)|\\[^(]|[^"\\])*)"/#)
        let usedTexts = try texts.map { match in
            // A value's place in the text is `%@` in the catalog, or its own specifier.
            let key = match.1.replacing(#/\\\([^()"]*(?:"([^"]*)")?\)/#) { $0.1 ?? "%@" }
            return try JSONDecoder().decode(String.self, from: Data("\"\(key)\"".utf8))
        }

        #expect(try Set(catalog().strings.keys) == Set(usedTexts))
    }

    @Test(arguments: languages)
    func translatesEveryText(into language: String) throws {
        for (text, entry) in try catalog().strings {
            #expect(entry.extractionState != "stale", "\(text)")
            let translation = try #require(entry.localizations[language], "\(text)").stringUnit
            #expect(translation.state == "translated", "\(text)")
            #expect(!translation.value.isEmpty, "\(text)")
            // The code has the English text, so the catalog's has to be the same.
            #expect(language != "en" || translation.value == text, "\(text)")
            // Punctuation saved in the wrong encoding starts like this. A plain "â" is a letter in French.
            #expect(!translation.value.contains("â€") && !translation.value.contains("\u{FFFD}"), "\(text)")

            // A translation can number its placeholders to use them in another order.
            #expect(try placeholders(in: translation.value) == placeholders(in: text), "\(text)")
        }
    }

    @Test func namesNoOtherLanguages() throws {
        for (text, entry) in try catalog().strings {
            #expect(entry.localizations.keys.sorted() == Self.languages, "\(text)")
        }
    }

    /// Placeholders in the wrong places still match the English text's, so this reads
    /// the languages that name the place first.
    @Test(arguments: zip(["zh-Hans", "zh-Hant"], ["未在 /Tools 找到 HandBrakeCLI。", "在 /Tools 找不到 HandBrakeCLI。"]))
    func aMissingToolIsNamedBeforeItsPlaceIs(_ language: String, _ message: String) throws {
        let format = try translation(of: "%@ was not found at %@.", into: language)
        #expect(String(format: format, "HandBrakeCLI", "/Tools") == message)
    }

    @Test(arguments: zip(["zh-Hans", "zh-Hant"], ["未在 /Presets 找到 SwiftRip 预设。", "在 /Presets 找不到 SwiftRip 預設集。"]))
    func aMissingPresetIsNamedBeforeItsPlaceIs(_ language: String, _ message: String) throws {
        let format = try translation(of: "%@ preset was not found at %@.", into: language)
        #expect(String(format: format, "SwiftRip", "/Presets") == message)
    }

    @Test(arguments: zip(["ru", "zh-Hans", "zh-Hant"], ["42\u{A0}%", "42%", "42%"]))
    func progressKeepsItsPercentSign(_ language: String, _ progress: String) throws {
        #expect(String(format: try translation(of: "%d percent", into: language), 42) == progress)
    }

    @Test(arguments: languages, [
        ["Movie Name.m4v", "MOVIE_NAME.m4v", "Movie Name - YYYY-MM-DD.m4v"],
        ["Glass", "Ping", "Hero", "None"]
    ])
    func choicesInOneMenuLookDifferent(in language: String, _ choices: [String]) throws {
        let translations = try choices.map { try translation(of: $0, into: language) }
        #expect(Set(translations).count == choices.count)
    }

    private nonisolated struct Catalog: Decodable {
        nonisolated struct Entry: Decodable {
            let extractionState: String?
            let localizations: [String: Localization]
        }

        nonisolated struct Localization: Decodable {
            let stringUnit: StringUnit
        }

        nonisolated struct StringUnit: Decodable {
            let state: String
            let value: String
        }

        let strings: [String: Entry]
    }

    private func catalog() throws -> Catalog {
        let data = try Data(contentsOf: Self.resourcesURL.appendingPathComponent("Localizable.xcstrings"))
        return try JSONDecoder().decode(Catalog.self, from: data)
    }

    private func translation(of text: String, into language: String) throws -> String {
        try #require(catalog().strings[text]?.localizations[language]).stringUnit.value
    }

    /// What each value is formatted as, by its number. Any other `%` is an error,
    /// because a format string shows a plain one only as `%%`.
    private func placeholders(in text: String) throws -> [Int: String] {
        let placeholder = #/%(?:(\d+)\$)?((?:\.\d+)?[@df])/#
        let format = text.replacing("%%", with: "")
        #expect(!format.replacing(placeholder, with: "").contains("%"), "\(text)")

        var placeholders: [Int: String] = [:]
        for (index, match) in format.matches(of: placeholder).enumerated() {
            let number = try match.1.map { try #require(Int($0)) } ?? index + 1
            #expect(placeholders.updateValue(String(match.2), forKey: number) == nil, "\(text)")
        }
        return placeholders
    }
}
