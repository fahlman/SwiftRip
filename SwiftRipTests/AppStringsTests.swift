//
//  AppStringsTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

/// The numbers in SwiftRip's texts. `StringCatalogTests` checks the texts themselves.
struct AppStringsTests {
    @Test func showsProgressInWholePercent() {
        #expect(AppStrings.percentComplete(42) == "42 percent")
    }

    @Test func logsKeepOneNumberFormat() {
        #expect(AppStrings.ripLogExitCode(1234) == "Exit code: 1234")
        #expect(AppStrings.ripLogElapsedSeconds(1234.567) == "1234.57 seconds")
    }
}
