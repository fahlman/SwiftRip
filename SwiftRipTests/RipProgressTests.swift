//
//  RipProgressTests.swift
//  SwiftRipTests
//

import Testing
@testable import SwiftRip

@MainActor
struct RipProgressTests {
    @Test func everyWholePercentIsShownAsItself() {
        for percent in 0...100 {
            #expect(RipProgress(value: Double(percent) / 100).percent == percent)
        }
    }
}
