//
//  HandBrakeReadErrorsTests.swift
//  SwiftRipTests
//

import Testing
@testable import SwiftRip

struct HandBrakeReadErrorsTests {
    private static let readError = "ERROR: dvdnav: Read Error, Error reading NAV packet.\n"

    @Test func anErrorWhileEncodingCutsTheMovie() {
        var readErrors = HandBrakeReadErrors()
        readErrors.read("[11:35:06] Starting work at: Sat May 23 11:35:06 2026\n")
        #expect(!readErrors.haveCutTheMovie)

        readErrors.read(Self.readError)
        readErrors.read("Encode done!\n")
        #expect(readErrors.haveCutTheMovie)
    }

    /// Some discs have titles that were never meant to be read.
    @Test func anErrorWhileLookingThroughTheTitlesDoesNot() {
        var readErrors = HandBrakeReadErrors()
        readErrors.read(Self.readError)
        readErrors.read("[11:35:06] Starting work at: Sat May 23 11:35:06 2026\n")
        readErrors.read("Encode done!\n")

        #expect(!readErrors.haveCutTheMovie)
    }
}
