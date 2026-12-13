// Logic coverage for the Mac bot-channel screen: which sessions route to it, the sidebar alert
// line, chart UI only for templates that have had records, a segment per template, records of
// inactive templates as status, the filter, and the Notify write/revert.
// No windows. Dependencies: XCTest, HibossKit, BotChannelFixtures.

import HibossKit
import XCTest
@testable import HibossIsland

@MainActor
final class BotChannelModelTests: XCTestCase {
    private typealias Fx = BotChannelFixtures
    private typealias Charts = BotChannelChartFixtures
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "BotChannelModelTests-\(UUID().uuidString)")
    }

    private func model(_ messages: [HistoryMessage], chart: RecordChartLoadState = .loading,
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
        XCTAssertTrue(BotChannelRoute.isIntegration(agentName: "deploy-bot", messages: []) { $0 == "deploy-bot" })
        XCTAssertTrue(BotChannelRoute.isIntegration(agentName: nil, messages: Fx.alertsOnly()) { _ in false })
        XCTAssertFalse(BotChannelRoute.isIntegration(agentName: "builder", messages: [agentMessage]) { _ in false })
    }

    func testSidebarShowsLatestAlertTitle() {
        XCTAssertEqual(BotChannelRoute.latestAlertTitle(messages: Fx.deployBot()), "Rollout slow")
        XCTAssertEqual(BotChannelRoute.latestAlertTitle(messages: Fx.alertsOnly()),
                       "API latency above 2 s on /v1/sessions for 5 minutes")
        let statusOnly = Fx.deployBot().filter { $0.metadata?.channelClass?.kind != .alert }
        XCTAssertNil(BotChannelRoute.latestAlertTitle(messages: statusOnly))
    }

    func testSidebarReadsEachIncomingTimestampAtMostOnce() {
        var messages = (0..<1024).map { index in
            Fx.message(String(index), at: String((index * 73) % 1024), cards: [],
                       channel: BotChannelClass(kind: .status))
        }
        messages.append(Fx.rollout("warning", at: "1024", progress: "75%"))
        var reads = 0
        let title = BotChannelRoute.latestAlertTitle(messages: messages) { time in
            reads += 1
            return Double(time).map(Date.init(timeIntervalSince1970:))
        }
        XCTAssertEqual(title, "Rollout slow")
        XCTAssertLessThanOrEqual(reads, messages.count)
    }

    func testAlertLookbackPreservesInputOrderForTiesAndInvalidDates() {
        for stamp in ["2026-12-01T12:00:00Z", "invalid"] {
            let statuses = (0..<BotChannelRoute.alertLookback).map { index in
                Fx.message(String(index), at: stamp, cards: [], channel: BotChannelClass(kind: .status))
            }
            let alert = Fx.rollout("alert", at: stamp, progress: "20%")
            XCTAssertNil(BotChannelRoute.latestAlertTitle(messages: statuses + [alert]))
            XCTAssertEqual(BotChannelRoute.latestAlertTitle(messages: [alert] + statuses), "Rollout slow")
        }
    }

    func testChannelWithoutTemplatesHasNoChartUI() {
        let model = model(Fx.alertsOnly(), chart: .loaded([]))
        XCTAssertFalse(model.showsChart)
        XCTAssertTrue(model.showsFilter)
        XCTAssertEqual(model.filters, [.all, .alerts, .status])
        let failed = self.model(Fx.alertsOnly(), chart: .failed)
        XCTAssertFalse(failed.showsChart, "a load error must not add chart UI to a bot without records")
        XCTAssertFalse(self.model(Fx.alertsOnly()).showsChart, "nothing is reserved while loading")
        let never = self.model(Fx.alertsOnly(), chart: .loaded([Charts.neverRecorded]))
        XCTAssertFalse(never.showsChart, "an active template that never recorded draws no card")
    }

    func testEachTemplateGetsACardAndASegmentInChartOrder() {
        let quiet = model(Fx.deployBot(records: false), chart: .loaded([Charts.quietDeploys]))
        XCTAssertTrue(quiet.showsChart)
        XCTAssertEqual(quiet.filters, [.all, .records(templateID: Fx.deploys), .alerts, .status])
        let failed = model(Fx.deployBot(), chart: .failed)
        XCTAssertTrue(failed.showsChart, "stamped records keep the error inside the card")
        XCTAssertEqual(failed.timeline.counts, BotFilterCounts(alerts: 3, status: 6), "records read as status")
        let rows = model(Fx.deployBot(), chart: .loaded([Charts.deploys, Charts.failedDeploys]))
        XCTAssertEqual(rows.filters, [.all, .records(templateID: Fx.deploys), .records(templateID: Fx.failed),
                                      .alerts, .status])
        XCTAssertEqual(rows.timeline.counts, BotFilterCounts(alerts: 3, status: 2, records: [Fx.deploys: 3, Fx.failed: 1]))
        guard case let .records(group)? = rows.sections.first?.items.dropFirst().first else { return XCTFail("no records row") }
        XCTAssertEqual(group.name, "Deploys")
        XCTAssertEqual(group.records.count, 3)
        let onlyFailed = model(Fx.deployBot(), chart: .loaded([Charts.failedDeploys]))
        XCTAssertEqual(onlyFailed.timeline.counts[.records(templateID: Fx.deploys)], 0,
                       "Deploys is not active: its messages read as status")
    }

    func testRefreshFailureKeepsLastCharts() async {
        let charts = RecordChartLoadState.loaded([Charts.deploys])
        let model = model(Fx.deployBot(), chart: charts, loader: { _ in throw URLError(.timedOut) })
        await model.loadChart()
        XCTAssertEqual(model.chart, charts)
        let fresh = self.model(Fx.deployBot(), loader: { _ in throw URLError(.timedOut) })
        XCTAssertTrue(fresh.isChartPending, "rows wait for the first answer")
        await fresh.loadChart()
        XCTAssertEqual(fresh.chart, .failed)
        XCTAssertFalse(fresh.isChartPending)
    }

    func testFilterIsStoredPerChannelAndFallsBackWhenHidden() {
        let deploy = model(Fx.deployBot(), chart: .loaded([Charts.deploys, Charts.failedDeploys]))
        deploy.select(.records(templateID: Fx.failed))
        XCTAssertEqual(deploy.filter, .records(templateID: Fx.failed))
        XCTAssertEqual(deploy.sections.flatMap(\.items).map(\.templateID), [Fx.failed])
        let reopened = model(Fx.alertsOnly(), chart: .loaded([]))
        XCTAssertEqual(reopened.filter, .all, "a stored template choice is ignored where the segment is hidden")
    }

    func testAnOpenRecordLineSurvivesUpdatesAndMovesNoOtherLine() throws {
        let model = model(Array(Fx.deployBot().dropLast(1)), chart: .loaded([Charts.deploys, Charts.failedDeploys]))
        func lines() -> [String] {
            model.timeline.items.compactMap { if case let .records(group) = $0 { group } else { nil } }
                .flatMap { $0.records.map(\.id) }
        }
        let before = lines()
        model.setRecordExpanded("d1#0", true)
        XCTAssertEqual(lines(), before, "opening a line changes no other line's id or order")
        XCTAssertTrue(model.isRecordExpanded("d1#0"))
        XCTAssertFalse(model.isRecordExpanded("d2#0"))
        model.update(messages: Fx.deployBot())
        XCTAssertTrue(model.isRecordExpanded("d1#0"), "a new record keeps the open line open")
        XCTAssertEqual(lines(), ["d3#0", "d2#0", "d1#0", "x1#0"])
    }

    func testNotifyLoadsAndWrites() async {
        let service = FakeNotify(level: .all)
        let model = model(Fx.deployBot(), notify: service)
        await model.loadNotify()
        XCTAssertEqual(model.notify.level, .all)
        await model.setNotify(.off)
        XCTAssertEqual(model.notify, BotNotifyState(level: .off, isLoaded: true))
        XCTAssertEqual(service.writes, [.off])
    }

    func testNotifyWriteFailureRevertsAndShowsError() async {
        let service = FakeNotify(level: .alerts, failsWrites: true)
        let model = model(Fx.deployBot(), notify: service)
        await model.loadNotify()
        await model.setNotify(.all)
        XCTAssertEqual(model.notify.level, .alerts)
        XCTAssertFalse(model.notify.isSaving)
        XCTAssertNotNil(model.notify.error)
        XCTAssertTrue(model.canChangeNotify)
    }

    func testExpandedStateSurvivesUpdates() {
        let model = model(Array(Fx.deployBot().prefix(2)))
        let id = MessageID(rawValue: "s-1280")
        model.setExpanded(id, true)
        model.update(messages: Fx.deployBot())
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
