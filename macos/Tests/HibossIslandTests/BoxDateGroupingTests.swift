// Verifies bulk date grouping preserves the per-item classifier across calendar boundaries.
// Exports: BoxDateGroupingTests with daylight-saving, year, invalid-date and ordering fixtures.
// Dependencies: Foundation, HibossKit and the Box presentation helpers.

import Foundation
import HibossKit
import XCTest
@testable import HibossIsland

final class BoxDateGroupingTests: XCTestCase {
    private func expectedSection(_ timestamp: String, now: Date, calendar: Calendar) -> BoxDateSection {
        guard let date = ISODate.parse(timestamp) else { return .earlier }
        if calendar.isDate(date, inSameDayAs: now) { return .today }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return .yesterday }
        let week = calendar.dateInterval(of: .weekOfYear, for: now)
        return week?.contains(date) == true ? .thisWeek : .earlier
    }

    func testYesterdayWinsWhenMondayStartsANewWeek() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.firstWeekday = 2
        try assertBoxDateSections([
            ("2026-10-12T01:00:00Z", .today), ("2026-10-11T01:00:00Z", .yesterday),
            ("2026-10-01T01:00:00Z", .earlier), ("bad", .earlier)
        ], at: "2026-10-12T12:00:00Z", calendar: calendar)
        try assertBoxDateSections([("2026-10-12T01:00:00Z", .thisWeek)],
                                  at: "2026-10-16T12:00:00Z", calendar: calendar)
    }

    func testBulkGroupingMatchesIndividualClassificationAcrossCalendarBoundaries() throws {
        let formatter = ISO8601DateFormatter()
        for identifier in [Calendar.Identifier.gregorian, .buddhist] {
            for zone in ["America/Los_Angeles", "Asia/Bangkok"] {
                var calendar = Calendar(identifier: identifier)
                calendar.timeZone = try XCTUnwrap(TimeZone(identifier: zone))
                for raw in ["2026-03-08T12:00:00Z", "2026-11-01T12:00:00Z", "2027-01-01T00:00:00Z"] {
                    let now = try XCTUnwrap(ISODate.parse(raw))
                    let items = (-240...240).map { hour in
                        BoxBrowserFixtures.item("hour-\(hour)", createdAt:
                            formatter.string(from: now.addingTimeInterval(Double(hour) * 3600)))
                    } + [BoxBrowserFixtures.item("invalid", createdAt: "invalid")]
                    let expected = Dictionary(grouping: items) {
                        expectedSection($0.createdAt, now: now, calendar: calendar)
                    }
                    XCTAssertEqual(BoxDateSection.grouped(items, now: now, calendar: calendar), expected,
                        "\(identifier), \(zone), \(raw)")
                }
            }
        }
    }
}

func assertBoxDateSections(
    _ cases: [(String, BoxDateSection)], at timestamp: String, calendar: Calendar,
    file: StaticString = #filePath, line: UInt = #line
) throws {
    let now = try XCTUnwrap(ISODate.parse(timestamp), file: file, line: line)
    let items = cases.map { date, _ in BoxBrowserFixtures.item(date, createdAt: date) }
    let sections = BoxDateSection.grouped(items, now: now, calendar: calendar)
    for section in BoxDateSection.allCases {
        XCTAssertEqual(sections[section, default: []].map(\.id), cases.filter { $0.1 == section }.map(\.0),
                       file: file, line: line)
    }
}
