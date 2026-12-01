// Grouping and stability for the bot-channel list: ×N folding (consecutive, within 2 hours, same
// key fields), consecutive-records groups per template and day, day sections, counts per template,
// the filter latch, and row ids and key fields that never change when an older page or a live
// event arrives. Record events of inactive templates read as status rows.
// Dependencies: XCTest, HibossKit and the synthetic BotFixtures.

import XCTest
@testable import HibossKit

final class BotEventGroupingTests: XCTestCase {
    private typealias Fx = BotFixtures
    private let host = "db-1"

    private let deploysTemplate = BotRecordTemplate(id: BotFixtures.deploys, name: "Deploys", unit: "s",
                                                    hasValue: true, seriesNames: ["api", "web", "worker"])
    private let failedTemplate = BotRecordTemplate(id: BotFixtures.failed, name: "Failed deploys")

    private func items(_ messages: [HistoryMessage]) -> [BotChannelItem] {
        BotEventGrouping.items(Fx.events(messages), templates: [deploysTemplate.id: deploysTemplate], calendar: Fx.utc)
    }

    func testConsecutiveRepeatsWithinTwoHoursFoldUnderTheOldestID() throws {
        let rows = items([Fx.diskWarning("w1", at: "2026-11-30T13:50:00Z", host: host),
                          Fx.diskWarning("w2", at: "2026-11-30T14:05:00Z", host: host),
                          Fx.diskWarning("w3", at: "2026-11-30T14:20:00Z", host: host)])
        XCTAssertEqual(rows.count, 1)
        guard case let .event(group) = rows[0] else { return XCTFail("expected an event row") }
        XCTAssertEqual(group.id, "w1")
        XCTAssertEqual(group.count, 3)
        XCTAssertEqual(group.latest.id, "w3", "the row shows the latest values")
        XCTAssertEqual(group.timeSpan.upperBound.timeIntervalSince(group.timeSpan.lowerBound), 30 * 60)
    }

    func testDifferentKeyFieldsAnotherEventInBetweenOrAGapOfTwoHoursKeepRowsApart() {
        let networks = items([Fx.diskWarning("a", at: "2026-11-30T13:00:00Z", host: "db-2"),
                              Fx.diskWarning("b", at: "2026-11-30T13:10:00Z", host: host)])
        XCTAssertEqual(networks.map(\.id), ["b", "a"])

        let between = items([Fx.diskWarning("a", at: "2026-11-30T13:00:00Z", host: host),
                             Fx.deployStarted("s", at: "2026-11-30T13:05:00Z", service: "api"),
                             Fx.diskWarning("b", at: "2026-11-30T13:10:00Z", host: host)])
        XCTAssertEqual(between.map(\.id), ["b", "s", "a"])

        let gap = items([Fx.diskWarning("a", at: "2026-11-30T11:00:00Z", host: host),
                         Fx.diskWarning("b", at: "2026-11-30T13:00:00Z", host: host)])
        XCTAssertEqual(gap.map(\.id), ["b", "a"], "exactly two hours apart does not fold")
        let near = items([Fx.diskWarning("a", at: "2026-11-30T11:00:01Z", host: host),
                          Fx.diskWarning("b", at: "2026-11-30T13:00:00Z", host: host)])
        XCTAssertEqual(near.map(\.id), ["a"])
    }

    func testConsecutiveRecordsGroupPerTemplateAndDayWithTheirTotal() throws {
        let rows = items([Fx.deploy("d1", at: "2026-11-30T10:05:00Z", service: "worker", build: "#1285", seconds: 51),
                          Fx.deploy("d2", at: "2026-11-30T13:47:00Z", service: "web", build: "#1286", seconds: 38),
                          Fx.deploy("d3", at: "2026-11-30T14:12:00Z"),
                          Fx.deployFailed("x1", at: "2026-11-30T14:15:00Z"),
                          Fx.diskWarning("w", at: "2026-11-30T14:20:00Z", host: host),
                          Fx.deploy("d0", at: "2026-11-29T23:00:00Z")])
        XCTAssertEqual(rows.map(\.id), ["w", "x1", "d1", "d0"], "another template or another day starts a new row")
        guard case let .records(group) = rows[2], case let .records(failed) = rows[1] else {
            return XCTFail("expected records rows")
        }
        XCTAssertEqual(group.records.map(\.id), ["d3#0", "d2#0", "d1#0"])
        XCTAssertEqual(group.name, "Deploys")
        XCTAssertEqual(group.totalUnits, 131)
        XCTAssertEqual(group.template?.format(units: 131), "131\u{2009}s")
        XCTAssertNil(failed.template, "a template the charts do not name has no chart entry")
        XCTAssertEqual(failed.name, "Deploy failed", "falls back to the message title")
    }

    func testDaySectionsFilterAndCounts() {
        let events = Fx.events([Fx.deployStarted("s0", at: "2026-11-29T20:00:00Z", service: "api"),
                                Fx.deployStarted("s1", at: "2026-11-30T13:29:00Z", service: "api"),
                                Fx.diskWarning("w1", at: "2026-11-30T13:31:00Z", host: "db-2"),
                                Fx.deploy("d1", at: "2026-11-30T14:12:00Z"),
                                Fx.deployFailed("x1", at: "2026-11-30T14:14:00Z")])
        let rows = BotEventGrouping.items(events, calendar: Fx.utc)
        let all = BotEventGrouping.sections(rows, calendar: Fx.utc)
        XCTAssertEqual(all.map { $0.items.map(\.id) }, [["x1", "d1", "w1", "s1"], ["s0"]])
        let alerts = BotEventGrouping.sections(rows, filter: .alerts, calendar: Fx.utc)
        XCTAssertEqual(alerts.map { $0.items.map(\.id) }, [["w1"]])
        let deploys = BotEventGrouping.sections(rows, filter: .records(templateID: Fx.deploys), calendar: Fx.utc)
        XCTAssertEqual(deploys.map { $0.items.map(\.id) }, [["d1"]])
        let counts = BotEventGrouping.counts(events)
        XCTAssertEqual(counts, BotFilterCounts(alerts: 1, status: 2, records: [Fx.deploys: 1, Fx.failed: 1]))
        XCTAssertEqual(counts[.all], 5)
        XCTAssertEqual(counts[.records(templateID: Fx.failed)], 1)
        XCTAssertEqual(counts.categories, 4, "each template is its own category")
    }

    func testFilterAppearsAtTwoCategoriesAndNeverHidesAgain() {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        timeline.update(messages: [Fx.diskWarning("w1", at: "2026-11-30T13:00:00Z", host: host)])
        XCTAssertFalse(timeline.showsFilter, "one category: no filter")
        timeline.update(messages: [Fx.diskWarning("w1", at: "2026-11-30T13:00:00Z", host: host),
                                   Fx.deployStarted("s1", at: "2026-11-30T12:00:00Z", service: "api")])
        XCTAssertTrue(timeline.showsFilter)
        timeline.update(messages: [Fx.diskWarning("w1", at: "2026-11-30T13:00:00Z", host: host)])
        XCTAssertTrue(timeline.showsFilter, "once visible, it stays visible")
        XCTAssertEqual(timeline.counts, BotFilterCounts(alerts: 1))
    }

    func testANewTopEventJoinsTheTopGroupWithoutChangingItsID() throws {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        var loaded = [Fx.diskWarning("w1", at: "2026-11-30T13:50:00Z", host: host),
                      Fx.diskWarning("w2", at: "2026-11-30T14:05:00Z", host: host)]
        timeline.update(messages: loaded)
        XCTAssertEqual(timeline.items.map(\.id), ["w1"])
        loaded.append(Fx.diskWarning("w3", at: "2026-11-30T14:20:00Z", host: host, usage: "97%"))
        timeline.update(messages: loaded)
        XCTAssertEqual(timeline.items.map(\.id), ["w1"])
        XCTAssertEqual(timeline.items.first?.events.count, 3)
        XCTAssertEqual(timeline.items.first?.events.first?.id, "w3")
        XCTAssertEqual(BotEventGrouping.items(timeline.events, calendar: Fx.utc).map(\.id), ["w1"],
                       "the pure grouping gives the same id")
    }

    func testAppendingAnOlderPageChangesNoExistingRowIDOrKeyFields() {
        let newer = [Fx.diskWarning("w3", at: "2026-11-30T14:20:00Z", host: host),
                     Fx.deployStarted("s2", at: "2026-11-30T13:30:00Z", service: "web"),
                     Fx.deploy("d1", at: "2026-11-30T13:00:00Z"),
                     Fx.diskWarning("w2", at: "2026-11-30T12:40:00Z", host: host)]
        // The older page holds a matching warning right below w2 (it joins w2's row) and a
        // same-title status for another service, which must not change s2's chips.
        let older = [Fx.diskWarning("w1", at: "2026-11-30T12:10:00Z", host: host),
                     Fx.deployStarted("s1", at: "2026-11-30T11:00:00Z", service: "api"),
                     Fx.deployStarted("s0", at: "2026-11-30T10:00:00Z", service: "api")]
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        timeline.update(messages: newer)
        let before = snapshot(timeline)
        timeline.update(messages: newer + older)
        let after = snapshot(timeline)
        for (id, row) in before {
            XCTAssertEqual(after[id]?.keyFields, row.keyFields, "row \(id) kept its key fields")
            XCTAssertEqual(after[id]?.latest, row.latest, "row \(id) kept its id and latest event")
        }
        XCTAssertEqual(timeline.items.map(\.id), ["w3", "s2", "d1", "w2", "s0"])
        XCTAssertEqual(timeline.items[3].events.map(\.id), ["w2", "w1"], "the older warning joined w2's row")
    }

    private func snapshot(_ timeline: BotChannelTimeline) -> [MessageID: (latest: MessageID, keyFields: [BotKeyField])] {
        Dictionary(uniqueKeysWithValues: timeline.items.map { ($0.id, ($0.events[0].id, $0.events[0].keyFields)) })
    }

    func testRebuildingReusesParsedEventsAndIgnoresBossMessages() {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        let note = HistoryMessage(id: "n1", body: "note", direction: "boss_to_agent", status: "delivered",
                                  priority: "normal", createdAt: "2026-11-30T15:00:00Z")
        timeline.update(messages: [note, Fx.deployStarted("s1", at: "2026-11-30T13:29:00Z", service: "api")])
        XCTAssertEqual(timeline.events.map(\.id), ["s1"])
    }

    func testVoiceOverReadsOneSentencePerRow() throws {
        let rows = items([Fx.diskWarning("w1", at: "2026-11-30T13:50:00Z", host: host),
                          Fx.diskWarning("w2", at: "2026-11-30T14:05:00Z", host: host),
                          Fx.diskWarning("w3", at: "2026-11-30T14:20:00Z", host: host)])
        guard case let .event(group) = rows[0] else { return XCTFail("expected an event row") }
        let time = group.latest.time.formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(BotEventSpeech.label(for: group), "Warning. Disk usage high, db-1, 3 times, last at \(time)")
        guard case let .event(payout) = items([Fx.payoutLow("p1", at: "2026-11-30T14:00:00Z", network: "Base")])[0] else {
            return XCTFail("expected an event row")
        }
        let hint = try XCTUnwrap(BotEventSpeech.hint(for: payout))
        XCTAssertTrue(hint.hasPrefix("Address ending FEE1 holds 0.0116 ETH"), hint)
        XCTAssertFalse(hint.contains("0x5EED"), "addresses are never read character by character")

        let deploys = items([Fx.deploy("d1", at: "2026-11-30T13:58:00Z", service: "worker", build: "#1285", seconds: 51),
                             Fx.deploy("d2", at: "2026-11-30T14:12:00Z")])
        guard case let .records(records) = deploys[0] else { return XCTFail("expected a records row") }
        let last = records.latestTime.formatted(date: .omitted, time: .shortened)
        XCTAssertEqual(BotEventSpeech.label(for: records), "2 × Deploys, 93\u{2009}s, last at \(last)")
        XCTAssertTrue(BotEventSpeech.hint(for: records).hasPrefix("api, #1287, 42 s, "), BotEventSpeech.hint(for: records))
    }

    func testFilterRawValuesRoundTripAndUnknownOnesAreRejected() {
        for filter in [BotFilter.all, .alerts, .status, .records(templateID: "tpl-1")] {
            XCTAssertEqual(BotFilter(rawValue: filter.rawValue), filter)
        }
        XCTAssertNil(BotFilter(rawValue: "fills"), "a stored Fills choice from older builds falls back")
        XCTAssertNil(BotFilter(rawValue: "records:"))
    }

    func testRecordsOfInactiveTemplatesReadAsStatusOnceTheTemplatesAreKnown() {
        var timeline = BotChannelTimeline(calendar: Fx.utc)
        let messages = [Fx.deploy("d1", at: "2026-11-30T13:00:00Z"), Fx.deploy("d2", at: "2026-11-30T13:10:00Z"),
                        Fx.deployFailed("x1", at: "2026-11-30T13:20:00Z")]
        timeline.update(messages: messages)
        XCTAssertEqual(timeline.items.map(\.kind), [.record, .record], "unknown templates keep their records")
        timeline.update(templates: [deploysTemplate])
        XCTAssertEqual(timeline.items.map(\.id), ["x1", "d1"])
        XCTAssertEqual(timeline.items.map(\.kind), [.status, .record], "Failed deploys is not active")
        XCTAssertEqual(timeline.counts, BotFilterCounts(status: 1, records: [Fx.deploys: 2]))
        guard case let .records(group) = timeline.items[1] else { return XCTFail("expected a records row") }
        XCTAssertEqual(group.template, deploysTemplate)
        timeline.update(templates: [deploysTemplate, failedTemplate])
        XCTAssertEqual(timeline.items.map(\.id), ["x1", "d1"], "row ids stay when a template turns on")
        XCTAssertEqual(timeline.items.map(\.kind), [.record, .record])
    }
}
