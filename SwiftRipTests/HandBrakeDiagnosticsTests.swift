//
//  HandBrakeDiagnosticsTests.swift
//  SwiftRipTests
//

import Testing
@testable import SwiftRip

struct HandBrakeDiagnosticsTests {
    private static let start = "[11:35:06] Starting work at: Sat May 23 11:35:06 2026\n"
    private static let readError = "ERROR: dvdnav: Read Error, Error reading NAV packet.\n"

    private func diagnostics(
        after lines: [String],
        on channel: HandBrakeOutputChannel = .standardError
    ) -> HandBrakeDiagnostics {
        var diagnostics = HandBrakeDiagnostics()
        for line in lines {
            diagnostics.read(HandBrakeOutput(channel: channel, text: line))
        }
        return diagnostics
    }

    @Test func anErrorWhileEncodingCutsTheMovie() {
        #expect(!diagnostics(after: [Self.start]).hasMissingParts)
        #expect(diagnostics(after: [Self.start, Self.readError, "Encode done!\n"]).hasMissingParts)
    }

    /// Some discs have titles that were never meant to be read.
    @Test func anErrorWhileLookingThroughTheTitlesDoesNot() {
        #expect(!diagnostics(after: [Self.readError, Self.start, "Encode done!\n"]).hasMissingParts)
    }

    /// HandBrake prints an error it held back right before the next one.
    @Test func anErrorHeldBackFromLookingThroughTheTitlesDoesNot() {
        let another = "ERROR: dvdnav: Another problem\n"
        let heldBack = [Self.readError, Self.start, Self.readError]
        #expect(!diagnostics(after: heldBack + [another]).hasMissingParts)
        #expect(diagnostics(after: heldBack + [Self.readError]).hasMissingParts)
        #expect(diagnostics(after: heldBack + [another, Self.readError]).hasMissingParts)
        #expect(diagnostics(after: [Self.readError, Self.start, another, Self.readError]).hasMissingParts)
    }

    /// HandBrake prints the paths of the disc and the movie as it starts.
    @Test func aPathThatReadsLikeAMessageIsNotOne() {
        #expect(!diagnostics(after: [
            Self.start,
            "[11:35:06]   + /Volumes/ERROR: dvdnav: Read Error/Movie\n",
            "[11:35:06]  * destination: /Movies/ERROR: dvdnav: Read Error.m4v\n"
        ]).hasMissingParts)
        #expect(!diagnostics(after: [
            "[11:35:01] scan: /Volumes/[11:35:06] Starting work at: /Movie\n",
            Self.readError
        ]).hasMissingParts)
    }

    @Test func onlyStandardErrorCounts() {
        #expect(!diagnostics(after: [Self.start, Self.readError], on: .standardOutput).hasMissingParts)
    }
}
