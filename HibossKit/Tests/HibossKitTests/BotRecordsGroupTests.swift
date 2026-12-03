// Grouped record rows: every line reaches its full original embed (all fields, footer, time), opening
// a line changes no other line's id or order, the group's own fold shows the latest three lines,
// and "Copy message text" holds the whole message. Dependencies: XCTest, SwiftUI, HibossKit, BotFixtures.

import SwiftUI
import XCTest
@testable import HibossKit

@MainActor
final class BotRecordsGroupTests: XCTestCase {
    private typealias Fx = BotFixtures
    private let template = BotRecordTemplate(id: BotFixtures.deploys, name: "Deploys", unit: "s", hasValue: true,
                                             seriesNames: ["api", "web", "worker"])

    private func group(_ count: Int = 3) throws -> BotRecordsGroup {
        let services = ["api", "web", "worker", "api", "web"]
        let messages = (0..<count).map { index in
            Fx.deploy("d\(index + 1)", at: String(format: "2026-11-30T14:%02d:00Z", 10 + index), service: services[index],
                      build: "#\(1285 + index)", seconds: Int64(40 + index))
        }
        let items = BotEventGrouping.items(Fx.events(messages), templates: [template.id: template], calendar: Fx.utc)
        return try XCTUnwrap(items.first.flatMap { item -> BotRecordsGroup? in
            guard case let .records(group) = item else { return nil }
            return group
        }, "expected a records row")
    }

    private func height(_ group: BotRecordsGroup, expanded: Bool = false, open: Set<String> = []) throws -> CGFloat {
        let row = BotRecordsGroupRow(group: group, palette: .standard(for: .light), layout: .compact,
                                     isExpanded: .constant(expanded), expandedRecords: .constant(open))
        let renderer = ImageRenderer(content: row.frame(width: 393))
        return CGFloat(try XCTUnwrap(renderer.cgImage).height) / renderer.scale
    }

    func testALineOpensToEveryFieldOfItsEmbed() throws {
        let group = try group()
        let record = try XCTUnwrap(group.records.first { $0.id == "d2#0" })
        XCTAssertEqual(record.columns.map(\.name), ["service", "build", "duration"], "the line shows the chosen columns")
        let card = try XCTUnwrap(group.card(for: record))
        XCTAssertEqual(card.fields.map(\.name), ["service", "build", "duration", "region"], "details hold every field")
        XCTAssertEqual(group.event(for: record)?.id, "d2")
        let closed = try height(group)
        XCTAssertGreaterThan(try height(group, open: ["d2#0"]), closed + 60, "the line opens in place to its fields")
    }

    func testOpeningOneLineChangesNoOtherLineIDOrOrder() throws {
        let group = try group()
        let before = group.records.map(\.id)
        var open: Set<String> = []
        open.insert("d2#0")
        _ = try height(group, open: open)
        XCTAssertEqual(group.records.map(\.id), before)
        XCTAssertEqual(before, ["d3#0", "d2#0", "d1#0"])
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        timeline.update(messages: (1...3).map { Fx.deploy("d\($0)", at: "2026-11-30T14:1\($0):00Z") })
        let rowID = timeline.items.first?.id
        timeline.update(messages: (1...4).map { Fx.deploy("d\($0)", at: "2026-11-30T14:1\($0):00Z") })
        XCTAssertEqual(timeline.items.first?.id, rowID, "a new record joins the row without changing its id")
    }

    func testTheGroupFoldsToTheLatestThreeLines() throws {
        let group = try group(5)
        XCTAssertEqual(group.records.count, 5)
        XCTAssertLessThan(try height(group), try height(group, expanded: true), "folded shows three lines and Show all")
        XCTAssertEqual(try height(try self.group(3)), try height(try self.group(3), expanded: true),
                       "three or fewer lines have nothing to fold")
    }

    func testMessageTextHoldsTheWholeMessage() throws {
        let event = BotEvent(message: Fx.deploy("d1", at: "2026-11-30T14:10:00Z"))
        XCTAssertEqual(event.messageText,
                       "Deploy finished | api | 42 s\nservice: api\nbuild: #1287\nduration: 42 s\nregion: eu-west")
    }
}
