// InboxStore tests: settled cards stay visible and session threads include replies.
// Exports: InboxStoreTests covering reply traces without a server round-trip.
// Dependencies: XCTest, HiBoss app target, HibossKit BossServing.

import HibossKit
import SwiftUI
import UIKit
import XCTest
@testable import HiBoss

@MainActor
final class InboxStoreTests: XCTestCase {
    func testTodayFirstAppearanceDoesNotRepeatCompletedStartupHistory() async throws {
        let api = MutableBossAPI(messages: [Self.older])
        let store = InboxStore(decisionAlertsEnabled: false)
        store.start(api: api)
        defer { store.stop() }
        await store.historyTask?.value
        XCTAssertEqual(api.historyReads, 1)
        let panels = PanelsModel(api: DemoHomePanelsAPI(), demoMode: false, autoload: false)
        let scene = try await hostWindowScene()
        let window = UIWindow(windowScene: scene)
        let appeared = expectation(description: "Today appeared")
        window.rootViewController = UIHostingController(rootView:
            HomeView(inbox: store, sessionAPI: nil, panels: panels, decisionID: .constant(nil),
                     showingDecision: .constant(false), showsDecisionInline: false, watchingVisible: .constant(false),
                     resultRoute: .constant(nil))
                .onAppear { appeared.fulfill() }
        )
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        await fulfillment(of: [appeared], timeout: 2)
        let settled = expectation(description: "initial view tasks completed")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { settled.fulfill() }
        await fulfillment(of: [settled], timeout: 2)
        XCTAssertEqual(api.historyReads, 1, "Today must reuse the inbox startup snapshot")
        XCTAssertTrue(store.didLoad)
        XCTAssertEqual(store.history.map(\.id), [Self.older.id])
    }

    func testInboxCardSettlesUntilHistoryDropsItWithoutReopeningToday() {
        let store = InboxStore(decisionAlertsEnabled: false)
        store.history = [Self.question, Self.older]
        store.requiredInputs = [Self.question]
        store.requiredInputLoaded = true
        // Pending and Today agree: both come from the server's open list.
        XCTAssertEqual(store.pending.map(\.id), ["q1"])
        XCTAssertEqual(store.todaySnapshot(now: .now).decisions.map(\.id), ["q1"])

        store.settleReply("Approve", for: "q1")
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertEqual(store.settledCards.map(\.id), ["q1"])
        XCTAssertEqual(store.settlement(for: "q1")?.answer, "Approve")
        XCTAssertTrue(store.todaySnapshot(now: .now).decisions.isEmpty)

        // History that still holds the question never reopens it once the server drops it.
        store.requiredInputs = []
        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertTrue(store.todaySnapshot(now: .now).decisions.isEmpty)
        store.history = [Self.older]
        XCTAssertTrue(store.settledCards.isEmpty)
    }

    func testReplySettlesCardInPlaceAndKeepsBossReplyInSession() async {
        let api = MutableBossAPI(messages: [Self.question, Self.older])
        let store = InboxStore(reconnectDelay: .milliseconds(10), decisionAlertsEnabled: false)
        store.start(api: api)
        await store.refresh()
        await waitUntil { store.hasCompleteRequiredInputs }
        XCTAssertTrue(store.hasCompleteRequiredInputs)

        XCTAssertEqual(store.pending.map(\.id), ["q1"])
        XCTAssertTrue(store.settledCards.isEmpty)

        let result = await store.reply("Approve", to: "q1")
        XCTAssertEqual(result, .sent)
        await store.refresh()

        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertEqual(store.settledCards.map(\.id), ["q1"])
        let settlement = store.settlement(for: "q1")
        XCTAssertEqual(settlement?.answer, "Approve")
        XCTAssertEqual(settlement?.source, "ios")
        XCTAssertFalse(settlement?.answeredElsewhere ?? true)

        let thread = store.messages(inSession: "sess-a")
        XCTAssertEqual(thread.map(\.id), ["old", "q1", "r-q1"])
        XCTAssertEqual(thread.last?.direction, "boss_to_agent")
        XCTAssertEqual(thread.last?.replyTo, "q1")
    }

    func testHistoryReplyRendersAsSettledEvenWithoutLocalTap() async {
        let api = MutableBossAPI(messages: [Self.answered, Self.elsewhere])
        let store = InboxStore(reconnectDelay: .milliseconds(10), decisionAlertsEnabled: false)
        store.start(api: api)
        await store.refresh()

        XCTAssertTrue(store.pending.isEmpty)
        XCTAssertEqual(store.settledCards.map(\.id), ["q2"])
        let settlement = store.settlement(for: "q2")
        XCTAssertEqual(settlement?.answer, "Hold")
        XCTAssertEqual(settlement?.sourceLabel, "Telegram")
        XCTAssertEqual(settlement?.answeredElsewhere, true)
    }

    func testTargetedMessageLoadsWithoutWaitingForHistory() async {
        let api = MutableBossAPI(messages: [Self.question, Self.older])
        let store = InboxStore(reconnectDelay: .milliseconds(10), decisionAlertsEnabled: false)
        store.start(api: api)

        let result = await store.loadMessage("q1")
        XCTAssertEqual(result, .loaded)
        XCTAssertEqual(store.message(for: "q1")?.body, "Ship it?")
    }

    private static let question = HistoryMessage(
        id: "q1", body: "Ship it?", agentName: "agent",
        direction: "agent_to_boss", status: "delivered", priority: "high",
        channel: "api", mode: "blocking", type: "approval_request",
        metadata: MessageMetadata(options: ["Approve", "Reject"]),
        createdAt: "2026-08-14T10:00:00Z",
        sessionId: "sess-a", sessionLabel: "feat"
    )

    private static let older = HistoryMessage(
        id: "old", body: "Earlier note", agentName: "agent",
        direction: "agent_to_boss", status: "delivered", priority: "normal",
        createdAt: "2026-08-14T09:00:00Z",
        sessionId: "sess-a", sessionLabel: "feat"
    )

    private static let answered = HistoryMessage(
        id: "q2", body: "Hold the release?", agentName: "agent",
        direction: "agent_to_boss", status: "replied", priority: "normal",
        metadata: MessageMetadata(options: ["Ship", "Hold"]),
        createdAt: "2026-08-14T10:00:00Z",
        sessionId: "sess-b"
    )

    private static let elsewhere = HistoryMessage(
        id: "r-q2", body: "Hold", agentName: "agent",
        direction: "boss_to_agent", status: "sent", priority: "normal",
        replyTo: "q2", metadata: MessageMetadata(options: [], source: "telegram"),
        createdAt: "2026-08-14T10:01:00Z",
        targetSessionId: "sess-b"
    )
}

private final class MutableBossAPI: BossServing, RequiredInputServing, @unchecked Sendable {
    var messages: [HistoryMessage]
    private let historyLock = NSLock()
    private var historyReadCount = 0
    var historyReads: Int { historyLock.withLock { historyReadCount } }

    init(messages: [HistoryMessage]) { self.messages = messages }

    func feedStream() async -> AsyncThrowingStream<HistoryMessage, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    func messageStream() async -> AsyncThrowingStream<BossEvent, Error> {
        AsyncThrowingStream { continuation in continuation.onTermination = { _ in } }
    }

    func fetchHistory() async throws -> [HistoryMessage] {
        historyLock.withLock { historyReadCount += 1 }
        return messages
    }

    /// The server's open list: unanswered agent messages with options or a blocking ask.
    func fetchRequiredInputs() async throws -> [HistoryMessage] {
        messages.filter {
            $0.direction == "agent_to_boss" && $0.status != "replied" && $0.status != "expired"
                && (!$0.options.isEmpty || $0.mode == "blocking")
        }
    }

    func requiredInputStream() async -> AsyncThrowingStream<RequiredInputEvent, Error> {
        AsyncThrowingStream { continuation in
            continuation.yield(.ready)
            continuation.onTermination = { _ in }
        }
    }

    func fetchMessage(_ messageID: MessageID) async throws -> MessageDetail {
        guard let message = messages.first(where: { $0.id == messageID }) else {
            throw HibossAPIError.requestFailed(status: 404, message: "")
        }
        return MessageDetail(
            message: message,
            replies: messages.filter { $0.replyTo == messageID.rawValue }
        )
    }

    func reply(to messageID: MessageID, with choice: String) async throws -> ReplyOutcome {
        guard let index = messages.firstIndex(where: { $0.id == messageID }) else { return .accepted }
        let parent = messages[index]
        messages[index] = HistoryMessage(
            id: parent.id, body: parent.body, agentName: parent.agentName,
            direction: parent.direction, status: "replied", priority: parent.priority,
            channel: parent.channel, mode: parent.mode, type: parent.type,
            metadata: parent.metadata, createdAt: parent.createdAt,
            sessionId: parent.sessionId, sessionLabel: parent.sessionLabel
        )
        messages.append(HistoryMessage(
            id: MessageID(rawValue: "r-\(messageID.rawValue)"), body: choice, agentName: parent.agentName,
            direction: "boss_to_agent", status: "sent", priority: "normal",
            replyTo: messageID.rawValue, metadata: MessageMetadata(options: [], source: "ios"),
            createdAt: "2026-08-14T10:02:00Z",
            targetSessionId: parent.sessionId
        ))
        return .accepted
    }
}
