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

    /// The Buddhist calendar, which Macs in Thailand use, calls 2026 the year 2569.
    @Test(arguments: zip([Calendar.Identifier.gregorian, .buddhist], [2026, 2569]))
    func namesTheSameDayInEveryCalendar(_ identifier: Calendar.Identifier, _ year: Int) throws {
        var calendar = Calendar(identifier: identifier)
        calendar.timeZone = .gmt
        let noon = try #require(calendar.date(from: DateComponents(year: year, month: 5, day: 18, hour: 12)))

        #expect(FileNameDate.day(noon, timeZone: .gmt) == "2026-05-18")
        #expect(FileNameDate.second(noon, timeZone: .gmt) == "2026-05-18-120000")
    }
}
