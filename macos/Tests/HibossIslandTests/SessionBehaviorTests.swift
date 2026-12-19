// Verifies session reply scope, shared ordering, missing facts, and recorded outcomes.
// Exports: SessionBehaviorTests with API-backed drafts and panel isolation checks.
// Dependencies: XCTest, HibossKit, ScriptedBossAPI, and native session components.

import HibossKit
import XCTest
@testable import HibossIsland

@MainActor
final class SessionBehaviorTests: XCTestCase {
    func testComposerReusesReplyTargetsDuringDraftEdits() {
        let history = (0..<100).map {
            message(MessageID(rawValue: "update-\($0)"), at: Double($0))
        }
        let value = context(history: Array(history.reversed()))
        var target = SessionReplyTarget()
        target.edit("Draft", for: history[0])
        let started = ContinuousClock.now
        for _ in 0..<500 {
            XCTAssertEqual(target.message(in: value)?.id, history[0].id)
            XCTAssertEqual(target.newerMessage(in: value)?.id, history[99].id)
        }
        let elapsed = started.duration(to: .now)
        print("Repeated session draft lookups: \(elapsed)")
        XCTAssertLessThan(elapsed, .milliseconds(50))
    }

    func testReplyTargetsNewestAgentMessageDespiteNewerBossAndPeerMessages() async throws {
        let history = [message("old", at: -100), message("new", at: -20),
            message("boss", at: -10, direction: "boss_to_agent"),
            message("peer", at: 0, session: "peer")]
        let api = ScriptedBossAPI(messages: [], history: history)
        let flow = OptionFlowStore()
        flow.connect(api: api)
        defer { flow.disconnect() }
        try await waitForCondition { flow.historyState == .loaded }
        let context = context(history: flow.historyMessages)
        let target = try XCTUnwrap(context.newestAgentMessage)
        XCTAssertEqual(target.id, "new")
        let reply = AttentionReplyState()
        reply.drafts["new"] = "  Please investigate the attachment.  "
        reply.drafts["old"] = "Keep the older draft"
        await reply.send(reply.drafts[target.id] ?? "", for: target.id, using: flow.answer)
        let receipts = await api.recordedReplies
        XCTAssertEqual(receipts,
            [RecordedReply(messageID: "new", choice: "Please investigate the attachment.")])
        XCTAssertNil(reply.drafts["new"])
        XCTAssertEqual(reply.drafts["old"], "Keep the older draft")
    }

    func testReplyFailureKeepsTheSessionDraftAndAcceptedRetryClearsIt() async {
        let reply = AttentionReplyState()
        let flow = OptionFlowStore()
        let rejected = ScriptedBossAPI(messages: [], replyError: .rejected)
        flow.connect(api: rejected)
        reply.drafts["new"] = "Review first"
        await reply.send("Review first", for: "new", using: flow.answer)
        XCTAssertEqual(reply.drafts["new"], "Review first")
        XCTAssertNotNil(reply.errors["new"])
        flow.disconnect()
        let accepted = ScriptedBossAPI(messages: [])
        flow.connect(api: accepted)
        defer { flow.disconnect() }
        await reply.send("Review first", for: "new", using: flow.answer)
        XCTAssertNil(reply.drafts["new"])
        XCTAssertNil(reply.errors["new"])
    }

    func testMissingFactsAndNoAgentMessageProduceNoInventedTargetOrProject() {
        let empty = context(history: [message("boss", direction: "boss_to_agent")])
        XCTAssertNil(empty.newestAgentMessage)
        XCTAssertNil(empty.facts)
        XCTAssertNil(empty.project)
        XCTAssertTrue(empty.peers.isEmpty)
        let partial = context(history: [], inventory: [session("session")])
        XCTAssertNil(partial.facts?.host)
        XCTAssertNil(partial.facts?.startedAt)
        XCTAssertNil(partial.facts?.agentName)
    }

    func testWaitingDecisionsAreTheSharedQueueFilteredBySessionWithoutReranking() {
        let history = [message("first", options: ["Ship"]),
            message("other", session: "peer", options: ["Wait"]),
            message("deadline", options: ["Hold"], deadline: Date.now.addingTimeInterval(100))]
        let value = context(history: history, requiredInputs: history)
        XCTAssertEqual(value.decisions, value.snapshot.today.decisions.filter {
            SessionGrouping.sessionKey(for: $0.message) == "session"
        })
        XCTAssertEqual(Set(value.decisions.map(\.id)), ["first", "deadline"])
    }

    func testPeersUseProjectIdentityAndExcludeSelfAndUnrelatedProjects() {
        let inventory = [session("session", project: "hiboss", projectID: "one"),
            session("peer", project: "renamed", projectID: "one"),
            session("other", project: "hiboss", projectID: "two")]
        let value = context(history: [], inventory: inventory)
        XCTAssertEqual(value.project, "hiboss")
        XCTAssertEqual(value.peers.map(\.id), ["peer"])
        let slugOnly = context(history: [], inventory: [session("session", project: "hiboss"),
            session("peer", project: "hiboss"), session("other", project: "elsewhere")])
        XCTAssertEqual(slugOnly.peers.map(\.id), ["peer"])
    }

    func testTimeoutBannerNeverClaimsABossChoiceOrApproval() {
        XCTAssertEqual(ResolvedBanner.title(for: .autoSelected(option: "Hold")),
            L("Default picked · not approval"))
        XCTAssertEqual(ResolvedBanner.title(for: .chosen(option: "Ship", source: "ios")),
            L("You chose \("Ship")"))
        XCTAssertEqual(ResolvedBanner.title(for: .expired), L("Expired without an answer"))
        XCTAssertNil(ResolvedBanner.title(for: .none))
        XCTAssertNil(ResolvedBanner.title(for: .open))
        XCTAssertEqual(ResolvedBanner.title(for: .dismissed(reason: .noneFit, source: "ios")),
            DismissReason.noneFit.outcomeTitle)
    }

    func testOutcomeIsOneLineNamingWhereTheAnswerCameFrom() {
        let chosen = L("You chose \("Keep")")
        XCTAssertEqual(ResolvedBanner.line(title: chosen, source: "iPhone"),
            chosen + " · " + AnswerAttribution.answeredOn("iPhone"))
        XCTAssertEqual(ResolvedBanner.line(title: chosen, source: nil), chosen,
            "An answer from this Mac names no device")
    }

    func testResolvedDecisionWithNoReplyReceiptDoesNotInventABossChoice() {
        let settled = HistoryMessage(id: "closed", body: "Ship?", agentName: "Agent",
            direction: "agent_to_boss", status: "replied", priority: "normal",
            metadata: MessageMetadata(options: ["Ship", "Hold"]), createdAt: "")
        XCTAssertEqual(ResolvedBanner.title(for: .none, message: settled),
            L("Resolved · answer unavailable"))
        let defaultOnly = HistoryMessage(id: "default", body: "Continue?", agentName: "Agent",
            direction: "agent_to_boss", status: "expired", priority: "normal",
            metadata: MessageMetadata(options: [], isExpired: true, defaultOption: "Hold"), createdAt: "")
        XCTAssertEqual(ResolvedBanner.title(for: .none, message: defaultOnly),
            L("Default picked · not approval"))
    }

    func testSessionCardsUseExactSessionIDsAndProgressKeepsAllPanels() async throws {
        let model = PanelsModel(api: try StubPanelsService(populated: true), demoMode: false, autoload: false)
        await model.load()
        XCTAssertEqual(model.tiles.count, 1)
        let visits = SessionCardsVisits()
        let mine = visits.model(sessionID: "session_1", panels: model)
        XCTAssertEqual(mine.cards.live.map(\.id) + mine.cards.earlier.map(\.id), ["panel_1"])
        XCTAssertNotNil(model.observedServerNow, "the visit starts at the payload's server time")
        XCTAssertTrue(visits.model(sessionID: "session_1", panels: model) === mine, "one visit per open session")
        XCTAssertTrue(visits.model(sessionID: "another", panels: model).cards.isEmpty)
        XCTAssertFalse(visits.model(sessionID: "session_1", panels: model) === mine, "returning starts a new visit")
        let fixture = try XCTUnwrap(PanelFixtures.load().all.first { $0.name == "bound-chart.json" })
        XCTAssertEqual(PanelDashboardContent(fixture: fixture, state: fixture.initialState).series?.values,
            [12, nil, 18])
    }

    func testSessionCardActionsOpenTheSheetScrolledForTheActionAndAcknowledgeInPlace() {
        XCTAssertNil(SessionCardRoute.route(for: .acknowledge, card: "c"))
        XCTAssertEqual(SessionCardRoute.route(for: .answer, card: "c")?.anchor, .questions)
        XCTAssertEqual(SessionCardRoute.route(for: .showBlocked, card: "c")?.anchor, .content)
        XCTAssertEqual(SessionCardRoute.route(for: .openDone, card: "c")?.anchor, .content)
        XCTAssertNil(SessionCardRoute.route(for: .open, card: "c")?.anchor)
        XCTAssertNil(SessionCardRoute.all.anchor)
        XCTAssertNotEqual(SessionCardRoute.card("c", .open).id, SessionCardRoute.all.id)
    }

    private func context(history: [HistoryMessage], inventory: [ProjectSession] = [],
                         requiredInputs: [HistoryMessage] = []) -> SessionContext {
        SessionContext(id: "session", snapshot: OverviewSnapshot(history: history, live: nil, now: .now,
            requiredInputs: requiredInputs, requiredInputLoaded: true),
            inventory: SessionInventory(sessions: inventory))
    }

    private func session(_ id: String, project: String? = nil, projectID: String? = nil) -> ProjectSession {
        ProjectSession(id: id, projectId: projectID, projectSlug: project, branch: nil,
            lastSeenAt: AttentionTestSupport.iso(.now))
    }

    private func message(
        _ id: MessageID, at seconds: TimeInterval = 0, session: String = "session",
        direction: String = "agent_to_boss", options: [String] = [], deadline: Date? = nil
    ) -> HistoryMessage {
        HistoryMessage(id: id, body: id.rawValue, agentName: "Agent", direction: direction,
            status: "delivered", priority: "normal", metadata: MessageMetadata(options: options,
                defaultOption: deadline == nil ? nil : "Hold"),
            expiresAt: deadline.map(AttentionTestSupport.iso),
            createdAt: AttentionTestSupport.iso(Date.now.addingTimeInterval(seconds)), sessionId: session)
    }
}
