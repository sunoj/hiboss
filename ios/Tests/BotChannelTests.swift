// Unit coverage for the bot-channel screen's routing and state: agent kind, then the webhook
// fallback, the notify level's optimistic change and revert, and the chart's no-fill rule.
// Exports BotChannelTests. Dependencies: XCTest, HibossKit and the app module. Synthetic values only.

import HibossKit
import XCTest
@testable import HiBoss

@MainActor
final class BotChannelTests: XCTestCase {
    private func message(source: String?) -> HistoryMessage {
        HistoryMessage(id: "m1", body: "Started", agentName: "px-filler", direction: "agent_to_boss",
                       status: "delivered", priority: "normal",
                       metadata: MessageMetadata(options: [], source: source), createdAt: "2026-11-30T10:00:00Z",
                       sessionId: "sess-bot")
    }

    func testAgentKindDecidesBeforeTheWebhookFallback() {
        let bots = AgentAvatarStore(agents: [BossAgent(id: "b", name: "px-filler", kind: "integration"),
                                             BossAgent(id: "a", name: "worker", kind: "agent")])
        XCTAssertTrue(BotChannelRoute.isIntegration(agent: "px-filler", agents: bots, events: [], messages: []),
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

    func testChannelWithoutFillHistoryShowsNoFillUI() async {
        let model = BotChannelModel()
        XCTAssertFalse(model.chartSettled)
        await model.loadChart(sessionID: "sess-bot", api: ChartStub(chart: FillChart(buckets: [], providers: [])))
        XCTAssertTrue(model.chartSettled)
        XCTAssertFalse(model.hasFillHistory)
        let quiet = FillChart(buckets: [], providers: [], lastFillAt: Date(timeIntervalSince1970: 1_700_000_000))
        await model.loadChart(sessionID: "sess-bot", api: ChartStub(chart: quiet))
        XCTAssertTrue(model.hasFillHistory)
        await model.loadChart(sessionID: "sess-bot", api: ChartStub(chart: nil))
        XCTAssertTrue(model.hasFillHistory, "a failed reload keeps the card that loaded")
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

private struct ChartStub: FillChartServing {
    let chart: FillChart?

    func fillChart(sessionID: String) async throws -> FillChart {
        guard let chart else { throw URLError(.timedOut) }
        return chart
    }
}

@MainActor
final class BotAvatarTests: XCTestCase {
    func testOnlyIntegrationSendersWearTheBotMark() {
        let agents = AgentAvatarStore(agents: [BossAgent(id: "b", name: "px-filler", kind: "integration"),
                                               BossAgent(id: "a", name: "worker", kind: "agent")])
        XCTAssertTrue(BotAvatar.isBot("px-filler", avatars: agents))
        XCTAssertFalse(BotAvatar.isBot("worker", avatars: agents))
        XCTAssertFalse(BotAvatar.isBot(nil, avatars: agents))
        XCTAssertFalse(BotAvatar.isBot("px-filler", avatars: nil))
    }
}
