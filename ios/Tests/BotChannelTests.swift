// Unit coverage for the bot-channel screen's routing and state: agent kind, then the webhook
// fallback, the notify level's optimistic change and revert, the record charts' "no template, no
// card" rule, segments per template, and records reading as status when the charts fail.
// Exports BotChannelTests. Dependencies: XCTest, HibossKit and the app module. Synthetic values only.

import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class BotChannelTests: XCTestCase {
    private func message(source: String?) -> HistoryMessage {
        HistoryMessage(id: "m1", body: "Started", agentName: "deploy-bot", direction: "agent_to_boss",
                       status: "delivered", priority: "normal",
                       metadata: MessageMetadata(options: [], source: source), createdAt: "2026-11-30T10:00:00Z",
                       sessionId: "sess-bot")
    }

    func testAgentKindDecidesBeforeTheWebhookFallback() {
        let bots = AgentAvatarStore(agents: [BossAgent(id: "b", name: "deploy-bot", kind: "integration"),
                                             BossAgent(id: "a", name: "worker", kind: "agent")])
        XCTAssertTrue(BotChannelRoute.isIntegration(agent: "deploy-bot", agents: bots, events: [], messages: []),
                      "an empty integration session still opens the bot screen")
        XCTAssertFalse(BotChannelRoute.isIntegration(agent: "worker", agents: bots, events: [],
                                                     messages: [message(source: "api")]))
        XCTAssertTrue(BotChannelRoute.isIntegration(agent: "unknown", agents: bots, events: [],
                                                    messages: [message(source: "webhook")]))
        XCTAssertFalse(BotChannelRoute.isIntegration(agent: nil, agents: nil, events: [],
                                                     messages: [message(source: "api")]))
        let event = SessionEvent(id: "e1", sessionId: "sess-bot", sequence: 1, kind: "message",
                                 payload: .object(["metadata": .object(["source": .string("webhook")])]),
                                 createdAt: "2026-11-30T10:00:00Z")
        XCTAssertTrue(BotChannelRoute.isIntegration(agent: nil, agents: nil, events: [event], messages: []))
    }

    func testNotifyChangeRevertsAndReportsOnFailure() async {
        let model = BotChannelModel()
        let api = NotifyStub(level: .alerts)
        await model.loadNotify(sessionID: "sess-bot", api: api)
        XCTAssertEqual(model.notify, .alerts)
        await model.setNotify(.off, sessionID: "sess-bot", api: api)
        XCTAssertEqual(model.notify, .off)
        XCTAssertNil(model.notifyError)
        api.fails = true
        await model.setNotify(.all, sessionID: "sess-bot", api: api)
        XCTAssertEqual(model.notify, .off, "a failed change reverts to the stored level")
        XCTAssertNotNil(model.notifyError)
    }

    func testChannelWithoutTemplatesShowsNoChartAndRecordsFollowTheCharts() async {
        let model = BotChannelModel()
        model.chartCache = RecordChartCache(directory: nil)
        model.update(messages: [record("d1", template: "tpl-deploys"), record("x1", template: "tpl-failed")])
        XCTAssertFalse(model.chartSettled)
        await model.loadChart(sessionID: "sess-bot", api: ChartStub(charts: []))
        XCTAssertTrue(model.chartSettled)
        XCTAssertFalse(model.showsCharts, "a channel without an active template shows no card")
        XCTAssertEqual(model.filters, [.all, .alerts, .status])
        XCTAssertEqual(model.timeline.items.map(\.kind), [.status, .status], "no active template: status rows")

        let deploys = chart("tpl-deploys", "Deploys", last: Date(timeIntervalSince1970: 1_700_000_000))
        await model.loadChart(sessionID: "sess-bot", api: ChartStub(charts: [deploys, chart("tpl-new", "Refunds", last: nil)]))
        XCTAssertTrue(model.showsCharts)
        XCTAssertEqual(model.filters, [.all, .records(templateID: "tpl-deploys"), .alerts, .status],
                       "a template that never recorded has no card and no segment")
        XCTAssertEqual(model.title(.records(templateID: "tpl-deploys")), "Deploys 1")
        XCTAssertEqual(model.timeline.items.map(\.kind), [.status, .record])
        await model.loadChart(sessionID: "sess-bot", api: ChartStub(charts: nil))
        XCTAssertEqual(model.chart, .loaded([deploys, chart("tpl-new", "Refunds", last: nil)]),
                       "a failed reload keeps the charts that loaded")
    }

    func testAFirstFailureShowsTheErrorCardAndRecordsAsStatus() async {
        let model = BotChannelModel()
        model.chartCache = RecordChartCache(directory: nil)
        model.update(messages: [record("d1", template: "tpl-deploys")])
        await model.loadChart(sessionID: "sess-bot", api: ChartStub(charts: nil))
        XCTAssertEqual(model.chart, .failed)
        XCTAssertTrue(model.showsCharts, "the error stays inside a card with Retry")
        XCTAssertEqual(model.timeline.items.map(\.kind), [.status])
    }

    private func record(_ id: String, template: String) -> HistoryMessage {
        let stamp = BotRecordStamp(template: template, embed: 0, columns: ["service": "api"])
        return HistoryMessage(id: MessageID(rawValue: id), body: "Deploy finished", agentName: "deploy-bot",
                              direction: "agent_to_boss", status: "delivered", priority: "normal",
                              metadata: MessageMetadata(options: [], source: "webhook",
                                                        channelClass: BotChannelClass(kind: .record, records: [stamp])),
                              createdAt: id == "d1" ? "2026-11-30T10:00:00Z" : "2026-11-30T13:00:00Z", sessionId: "sess-bot")
    }

    private func chart(_ id: String, _ name: String, last: Date?) -> RecordChart {
        RecordChart(templateID: id, name: name, buckets: [], lastRecordAt: last)
    }
}

private final class NotifyStub: ChannelNotifyServing, @unchecked Sendable {
    var level: ChannelNotifyLevel
    var fails = false

    init(level: ChannelNotifyLevel) { self.level = level }

    func channelNotifyLevel(sessionID: String) async throws -> ChannelNotifyLevel { level }

    func setChannelNotifyLevel(_ level: ChannelNotifyLevel, sessionID: String) async throws -> ChannelNotifyLevel {
        if fails { throw URLError(.notConnectedToInternet) }
        self.level = level
        return level
    }
}

private struct ChartStub: RecordChartServing {
    let charts: [RecordChart]?

    func recordCharts(sessionID: String) async throws -> [RecordChart] {
        guard let charts else { throw URLError(.timedOut) }
        return charts
    }
}

@MainActor
final class BotAvatarTests: XCTestCase {
    func testOnlyIntegrationSendersWearTheBotMark() {
        let agents = AgentAvatarStore(agents: [BossAgent(id: "b", name: "deploy-bot", kind: "integration"),
                                               BossAgent(id: "a", name: "worker", kind: "agent")])
        XCTAssertTrue(BotAvatar.isBot("deploy-bot", avatars: agents))
        XCTAssertFalse(BotAvatar.isBot("worker", avatars: agents))
        XCTAssertFalse(BotAvatar.isBot(nil, avatars: agents))
        XCTAssertFalse(BotAvatar.isBot("deploy-bot", avatars: nil))
    }
}
