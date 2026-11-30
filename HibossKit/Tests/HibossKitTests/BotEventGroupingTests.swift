// Grouping and stability for the bot-channel list: ×N folding (consecutive, within 2 hours, same
// key fields), consecutive-fills groups, day sections, counts, the filter latch, and row ids and key
// fields that never change when an older page or a live event arrives.
// Dependencies: XCTest, HibossKit and the synthetic BotFixtures.

import XCTest
@testable import HibossKit

final class BotEventGroupingTests: XCTestCase {
    private typealias Fx = BotFixtures
    private let arbitrum = "Arbitrum (42161)"

    private func items(_ messages: [HistoryMessage]) -> [BotChannelItem] {
        BotEventGrouping.items(Fx.events(messages), calendar: Fx.utc)
    }

    func testConsecutiveRepeatsWithinTwoHoursFoldUnderTheOldestID() throws {
        let rows = items([Fx.gasWarning("w1", at: "2026-11-30T13:50:00Z", network: arbitrum),
                          Fx.gasWarning("w2", at: "2026-11-30T14:05:00Z", network: arbitrum),
                          Fx.gasWarning("w3", at: "2026-11-30T14:20:00Z", network: arbitrum)])
        XCTAssertEqual(rows.count, 1)
        guard case let .event(group) = rows[0] else { return XCTFail("expected an event row") }
        XCTAssertEqual(group.id, "w1")
        XCTAssertEqual(group.count, 3)
        XCTAssertEqual(group.latest.id, "w3", "the row shows the latest values")
        XCTAssertEqual(group.timeSpan.upperBound.timeIntervalSince(group.timeSpan.lowerBound), 30 * 60)
    }

    func testDifferentKeyFieldsAnotherEventInBetweenOrAGapOfTwoHoursKeepRowsApart() {
        let networks = items([Fx.gasWarning("a", at: "2026-11-30T13:00:00Z", network: "BSC (56)"),
                              Fx.gasWarning("b", at: "2026-11-30T13:10:00Z", network: arbitrum)])
        XCTAssertEqual(networks.map(\.id), ["b", "a"])

        let between = items([Fx.gasWarning("a", at: "2026-11-30T13:00:00Z", network: arbitrum),
                             Fx.started("s", at: "2026-11-30T13:05:00Z", network: arbitrum),
                             Fx.gasWarning("b", at: "2026-11-30T13:10:00Z", network: arbitrum)])
        XCTAssertEqual(between.map(\.id), ["b", "s", "a"])

        let gap = items([Fx.gasWarning("a", at: "2026-11-30T11:00:00Z", network: arbitrum),
                         Fx.gasWarning("b", at: "2026-11-30T13:00:00Z", network: arbitrum)])
        XCTAssertEqual(gap.map(\.id), ["b", "a"], "exactly two hours apart does not fold")
        let near = items([Fx.gasWarning("a", at: "2026-11-30T11:00:01Z", network: arbitrum),
                          Fx.gasWarning("b", at: "2026-11-30T13:00:00Z", network: arbitrum)])
        XCTAssertEqual(near.map(\.id), ["a"])
    }

    func testConsecutiveFillsGroupPerDayWithNetSumAndNeverFoldAsRepeats() throws {
        let rows = items([Fx.fill("f1", at: "2026-11-30T10:05:00Z", net: "$0.0277", tail: "0cc3"),
                          Fx.fill("f2", at: "2026-11-30T13:47:00Z", network: "Arbitrum", pair: "USDC/WETH",
                                  provider: "beta", net: "$0.0888", tail: "0bb2"),
                          Fx.fill("f3", at: "2026-11-30T14:12:00Z", tail: "0aa1"),
                          Fx.gasWarning("w", at: "2026-11-30T14:20:00Z", network: arbitrum),
                          Fx.fill("f0", at: "2026-11-29T23:00:00Z", tail: "0dd4")])
        XCTAssertEqual(rows.map(\.id), ["w", "f1", "f0"])
        guard case let .fills(group) = rows[1] else { return XCTFail("expected a fills row") }
        XCTAssertEqual(group.fills.map(\.id), ["f3#0", "f2#0", "f1#0"])
        XCTAssertEqual(group.netUnits, 1_784)
        XCTAssertEqual(BotFormat.money(units: group.netUnits), "+$0.1784")
    }

    func testDaySectionsFilterAndCounts() {
        let events = Fx.events([Fx.started("s0", at: "2026-11-29T20:00:00Z", network: arbitrum),
                                Fx.started("s1", at: "2026-11-30T13:29:00Z", network: arbitrum),
                                Fx.gasWarning("w1", at: "2026-11-30T13:31:00Z", network: "BSC (56)"),
                                Fx.fill("f1", at: "2026-11-30T14:12:00Z")])
        let rows = BotEventGrouping.items(events, calendar: Fx.utc)
        let all = BotEventGrouping.sections(rows, calendar: Fx.utc)
        XCTAssertEqual(all.map { $0.items.map(\.id) }, [["f1", "w1", "s1"], ["s0"]])
        let alerts = BotEventGrouping.sections(rows, filter: .alerts, calendar: Fx.utc)
        XCTAssertEqual(alerts.map { $0.items.map(\.id) }, [["w1"]])
        XCTAssertEqual(BotEventGrouping.counts(events), BotFilterCounts(alerts: 1, fills: 1, status: 2))
        XCTAssertEqual(BotEventGrouping.counts(events)[.all], 4)
    }

    func testFilterAppearsAtTwoCategoriesAndNeverHidesAgain() {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        timeline.update(messages: [Fx.gasWarning("w1", at: "2026-11-30T13:00:00Z", network: arbitrum)])
        XCTAssertFalse(timeline.showsFilter, "one category: no filter")
        timeline.update(messages: [Fx.gasWarning("w1", at: "2026-11-30T13:00:00Z", network: arbitrum),
                                   Fx.started("s1", at: "2026-11-30T12:00:00Z", network: arbitrum)])
        XCTAssertTrue(timeline.showsFilter)
        timeline.update(messages: [Fx.gasWarning("w1", at: "2026-11-30T13:00:00Z", network: arbitrum)])
        XCTAssertTrue(timeline.showsFilter, "once visible, it stays visible")
        XCTAssertEqual(timeline.counts, BotFilterCounts(alerts: 1))
    }

    func testANewTopEventJoinsTheTopGroupWithoutChangingItsID() throws {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        var loaded = [Fx.gasWarning("w1", at: "2026-11-30T13:50:00Z", network: arbitrum),
                      Fx.gasWarning("w2", at: "2026-11-30T14:05:00Z", network: arbitrum)]
        timeline.update(messages: loaded)
        XCTAssertEqual(timeline.items.map(\.id), ["w1"])
        loaded.append(Fx.gasWarning("w3", at: "2026-11-30T14:20:00Z", network: arbitrum, balance: "0.01100"))
        timeline.update(messages: loaded)
        XCTAssertEqual(timeline.items.map(\.id), ["w1"])
        XCTAssertEqual(timeline.items.first?.events.count, 3)
        XCTAssertEqual(timeline.items.first?.events.first?.id, "w3")
        XCTAssertEqual(BotEventGrouping.items(timeline.events, calendar: Fx.utc).map(\.id), ["w1"],
                       "the pure grouping gives the same id")
    }

    func testAppendingAnOlderPageChangesNoExistingRowIDOrKeyFields() {
        let newer = [Fx.gasWarning("w3", at: "2026-11-30T14:20:00Z", network: arbitrum),
                     Fx.started("s2", at: "2026-11-30T13:30:00Z", network: "BSC (56)"),
                     Fx.fill("f1", at: "2026-11-30T13:00:00Z"),
                     Fx.gasWarning("w2", at: "2026-11-30T12:40:00Z", network: arbitrum)]
        // The older page holds a matching warning right below w2 (it joins w2's row) and a
        // same-title status for another network, which must not change s2's chips.
        let older = [Fx.gasWarning("w1", at: "2026-11-30T12:10:00Z", network: arbitrum),
                     Fx.started("s1", at: "2026-11-30T11:00:00Z", network: arbitrum),
                     Fx.started("s0", at: "2026-11-30T10:00:00Z", network: arbitrum)]
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        timeline.update(messages: newer)
        let before = snapshot(timeline)
        timeline.update(messages: newer + older)
        let after = snapshot(timeline)
        for (id, row) in before {
            XCTAssertEqual(after[id]?.keyFields, row.keyFields, "row \(id) kept its key fields")
            XCTAssertEqual(after[id]?.latest, row.latest, "row \(id) kept its id and latest event")
        }
        XCTAssertEqual(timeline.items.map(\.id), ["w3", "s2", "f1", "w2", "s0"])
        XCTAssertEqual(timeline.items[3].events.map(\.id), ["w2", "w1"], "the older warning joined w2's row")
    }

    private func snapshot(_ timeline: BotChannelTimeline) -> [MessageID: (latest: MessageID, keyFields: [BotKeyField])] {
        Dictionary(uniqueKeysWithValues: timeline.items.map { ($0.id, ($0.events[0].id, $0.events[0].keyFields)) })
    }

    func testRebuildingReusesParsedEventsAndIgnoresBossMessages() {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        let note = HistoryMessage(id: "n1", body: "note", direction: "boss_to_agent", status: "delivered",
                                  priority: "normal", createdAt: "2026-11-30T15:00:00Z")
        timeline.update(messages: [note, Fx.started("s1", at: "2026-11-30T13:29:00Z", network: arbitrum)])
        XCTAssertEqual(timeline.events.map(\.id), ["s1"])
    }

    func testVoiceOverReadsOneSentencePerRow() throws {
        let rows = items([Fx.gasWarning("w1", at: "2026-11-30T13:50:00Z", network: arbitrum),
                          Fx.gasWarning("w2", at: "2026-11-30T14:05:00Z", network: arbitrum),
                          Fx.gasWarning("w3", at: "2026-11-30T14:20:00Z", network: arbitrum)])
        guard case let .event(group) = rows[0] else { return XCTFail("expected an event row") }
        let time = group.latest.time.formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(BotEventSpeech.label(for: group),
                       "Warning. Executor gas balance low, Arbitrum 42161, 3 times, last at \(time)")
        let hint = try XCTUnwrap(BotEventSpeech.hint(for: group))
        XCTAssertTrue(hint.hasPrefix("Address ending FEE1 holds 0.01161 native"), hint)
        XCTAssertFalse(hint.contains("0x5EED"), "addresses are never read character by character")
    }
}
