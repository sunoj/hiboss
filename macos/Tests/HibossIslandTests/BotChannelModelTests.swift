// Logic coverage for the Mac bot-channel screen: which sessions route to it, the sidebar alert
// line, fill UI only for channels that have had fills, the filter, and the Notify write/revert.
// No windows. Dependencies: XCTest, HibossKit, BotChannelFixtures.

import HibossKit
import XCTest
@testable import HibossIsland

@MainActor
final class BotChannelModelTests: XCTestCase {
    private typealias Fx = BotChannelFixtures
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "BotChannelModelTests-\(UUID().uuidString)")
    }

    private func model(_ messages: [HistoryMessage], chart: FillChartLoadState = .loading,
                       notify: (any ChannelNotifyServing)? = nil,
                       loader: BotChannelModel.ChartLoader? = nil) -> BotChannelModel {
        let model = BotChannelModel(sessionID: Fx.sessionID, notifyService: notify, chartLoader: loader,
                                    calendar: .init(identifier: .gregorian), chart: chart, defaults: defaults)
        model.update(messages: messages)
        return model
    }

    func testRoutesByAgentKindThenWebhookSource() {
        let agentMessage = HistoryMessage(id: MessageID(rawValue: "m1"), body: "Done", agentName: "builder",
                                          direction: "agent_to_boss", status: "delivered", priority: "normal",
                                          createdAt: "2026-11-30T10:00:00Z", sessionId: "s1")
        XCTAssertTrue(BotChannelRoute.isIntegration(agentName: "px-filler", messages: []) { $0 == "px-filler" })
        XCTAssertTrue(BotChannelRoute.isIntegration(agentName: nil, messages: Fx.alertsOnly()) { _ in false })
        XCTAssertFalse(BotChannelRoute.isIntegration(agentName: "builder", messages: [agentMessage]) { _ in false })
    }

    func testSidebarShowsLatestAlertTitle() {
        XCTAssertEqual(BotChannelRoute.latestAlertTitle(messages: Fx.trading()), "Executor gas balance low")
        XCTAssertEqual(BotChannelRoute.latestAlertTitle(messages: Fx.alertsOnly()),
                       "API latency above 2 s on /v1/sessions for 5 minutes")
        let statusOnly = Fx.trading().filter { $0.metadata?.channelClass?.kind != .alert }
        XCTAssertNil(BotChannelRoute.latestAlertTitle(messages: statusOnly))
    }

    func testNeverFilledChannelHasNoFillUI() {
        let model = model(Fx.alertsOnly(), chart: .loaded(Fx.neverFilled))
        XCTAssertFalse(model.showsChart)
        XCTAssertTrue(model.showsFilter)
        XCTAssertEqual(model.filters, [.all, .alerts, .status])
        let failed = self.model(Fx.alertsOnly(), chart: .failed)
        XCTAssertFalse(failed.showsChart, "a load error must not add fill UI to a non-trading bot")
        XCTAssertFalse(self.model(Fx.alertsOnly()).showsChart, "nothing is reserved while loading")
    }

    func testTradingChannelsShowChartAndFillsSegment() {
        let quiet = model(Fx.trading(fills: false), chart: .loaded(Fx.chart(fills: false)))
        XCTAssertTrue(quiet.showsChart)
        XCTAssertEqual(quiet.filters, [.all, .alerts, .fills, .status])
        let failed = model(Fx.trading(), chart: .failed)
        XCTAssertTrue(failed.showsChart, "fill events keep the error inside the card")
        let rows = model(Fx.trading(), chart: .loaded(Fx.chart(fills: true)))
        XCTAssertEqual(rows.timeline.counts, BotFilterCounts(alerts: 4, fills: 3, status: 2))
        guard case let .event(first)? = rows.sections.first?.items.first else { return XCTFail("no rows") }
        XCTAssertEqual(first.count, 3)
    }

    func testRefreshFailureKeepsLastChart() async {
        let model = model(Fx.trading(), chart: .loaded(Fx.chart(fills: true)), loader: { _ in throw URLError(.timedOut) })
        await model.loadChart()
        XCTAssertEqual(model.chart, .loaded(Fx.chart(fills: true)))
        let fresh = self.model(Fx.trading(), loader: { _ in throw URLError(.timedOut) })
        await fresh.loadChart()
        XCTAssertEqual(fresh.chart, .failed)
    }

    func testFilterIsStoredPerChannelAndFallsBackWhenHidden() {
        let trading = model(Fx.trading(), chart: .loaded(Fx.chart(fills: true)))
        trading.select(.fills)
        XCTAssertEqual(trading.filter, .fills)
        XCTAssertEqual(trading.sections.flatMap(\.items).map(\.kind), [.fill])
        let reopened = model(Fx.alertsOnly(), chart: .loaded(Fx.neverFilled))
        XCTAssertEqual(reopened.filter, .all, "a stored Fills choice is ignored where the segment is hidden")
    }

    func testNotifyLoadsAndWrites() async {
        let service = FakeNotify(level: .all)
        let model = model(Fx.trading(), notify: service)
        await model.loadNotify()
        XCTAssertEqual(model.notify.level, .all)
        await model.setNotify(.off)
        XCTAssertEqual(model.notify, BotNotifyState(level: .off, isLoaded: true))
        XCTAssertEqual(service.writes, [.off])
    }

    func testNotifyWriteFailureRevertsAndShowsError() async {
        let service = FakeNotify(level: .alerts, failsWrites: true)
        let model = model(Fx.trading(), notify: service)
        await model.loadNotify()
        await model.setNotify(.all)
        XCTAssertEqual(model.notify.level, .alerts)
        XCTAssertFalse(model.notify.isSaving)
        XCTAssertNotNil(model.notify.error)
        XCTAssertTrue(model.canChangeNotify)
    }

    func testExpandedStateSurvivesUpdates() {
        let model = model(Array(Fx.trading().prefix(2)))
        let id = MessageID(rawValue: "s-bsc")
        model.setExpanded(id, true)
        model.update(messages: Fx.trading())
        XCTAssertTrue(model.isExpanded(id))
        XCTAssertTrue(model.timeline.items.contains { $0.id == id })
    }
}

private final class FakeNotify: ChannelNotifyServing, @unchecked Sendable {
    private let lock = NSLock()
    private var level: ChannelNotifyLevel
    private let failsWrites: Bool
    private var recorded: [ChannelNotifyLevel] = []

    init(level: ChannelNotifyLevel, failsWrites: Bool = false) {
        self.level = level
        self.failsWrites = failsWrites
    }

    var writes: [ChannelNotifyLevel] { lock.withLock { recorded } }

    func channelNotifyLevel(sessionID: String) async throws -> ChannelNotifyLevel { lock.withLock { level } }

    func setChannelNotifyLevel(_ level: ChannelNotifyLevel, sessionID: String) async throws -> ChannelNotifyLevel {
        if failsWrites { throw URLError(.badServerResponse) }
        return lock.withLock {
            recorded.append(level)
            self.level = level
            return level
        }
    }
}
