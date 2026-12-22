//
//  FileNameDateTests.swift
//  SwiftRipTests
//

import Foundation
import Testing
@testable import SwiftRip

struct FileNameDateTests {
    /// 2026-01-02 03:04:05 GMT, still January 1 in New York.
    private let date = Date(timeIntervalSince1970: 1_767_323_045)

    @Test func usesTheGivenTimeZone() throws {
        let newYork = try #require(TimeZone(identifier: "America/New_York"))

        #expect(FileNameDate.day(date, timeZone: .gmt) == "2026-01-02")
        #expect(FileNameDate.second(date, timeZone: .gmt) == "2026-01-02-030405")
        #expect(FileNameDate.day(date, timeZone: newYork) == "2026-01-01")
        #expect(FileNameDate.second(date, timeZone: newYork) == "2026-01-01-220405")
    }
}
