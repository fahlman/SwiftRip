//
//  FileNameDate.swift
//  SwiftRip
//

import Foundation

/// Dates for file names, in the Mac's time zone. ISO 8601 always means the same
/// calendar and digits, so names sort by date whatever calendar, language or
/// region the Mac uses.
nonisolated enum FileNameDate {
    /// Such as 2026-12-21.
    static func day(_ date: Date, timeZone: TimeZone = .current) -> String {
        date.formatted(Date.ISO8601FormatStyle(timeZone: timeZone).year().month().day())
    }

    /// Such as 2026-12-21-214629.
    static func second(_ date: Date, timeZone: TimeZone = .current) -> String {
        let time = Date.ISO8601FormatStyle(timeSeparator: .omitted, timeZone: timeZone)
            .time(includingFractionalSeconds: false)
        return "\(day(date, timeZone: timeZone))-\(date.formatted(time))"
    }
}
