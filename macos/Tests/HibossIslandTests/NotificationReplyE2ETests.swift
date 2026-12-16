// Notification-opened detail replies through the injected flow callback, keyed by the loaded id.
// Exports: NotificationReplyE2ETests over accepted, closed-decision and failed outcomes.
// Dependencies: XCTest, NotificationMessageDetail, OptionFlowStore.answer, OutcomeScriptAPI.

import XCTest
import HibossKit
@testable import HibossIsland

@MainActor
final class NotificationReplyE2ETests: XCTestCase {

    func testAcceptedReplyReachesServerUnderLoadedIdAndClearsOnlyItsDraft() async throws {
        let api = OutcomeScriptAPI(questions: ["q"], steps: [.accept])
        let flow = try await connected(api)
        defer { flow.disconnect() }
        let reply = AttentionReplyState()
        reply.drafts["q"] = "Ship it"
        reply.drafts["other"] = "Keep this draft"

        let feedback = try await send(reply.drafts["q"] ?? "", to: "q", flow: flow, reply: reply)

        XCTAssertNil(feedback)
        let recorded = await api.recordedReplies
        XCTAssertEqual(recorded, [RecordedReply(messageID: "q", choice: "Ship it")])
        XCTAssertNil(reply.drafts["q"])
        XCTAssertNil(reply.errors["q"])
        XCTAssertEqual(reply.drafts["other"], "Keep this draft")
        // The send returns before history refreshes; the server's status arrives in the background.
        try await waitForCondition { flow.historyMessages.first { $0.id == "q" }?.status == "replied" }
    }

    func testClosedDecisionAndFailureKeepDraftsWithTypedFeedback() async throws {
        let api = OutcomeScriptAPI(questions: ["a", "b"], steps: [.conflictUnrecorded, .fail])
        let flow = try await connected(api)
        defer { flow.disconnect() }
        let reply = AttentionReplyState()
        reply.drafts["a"] = "Hold until Monday"
        reply.drafts["b"] = "Roll back first"

        let closed = try await send("Hold until Monday", to: "a", flow: flow, reply: reply)
        let failed = try await send("Roll back first", to: "b", flow: flow, reply: reply)

        XCTAssertEqual(closed, .alreadyResolved)
        XCTAssertEqual(reply.errors["a"]?.text, L("No longer open"))
        XCTAssertEqual(reply.drafts["a"], "Hold until Monday")
        XCTAssertEqual(failed, .failed("The reply was rejected."))
        XCTAssertEqual(reply.errors["b"]?.text, L("Reply failed. Your draft is saved. Try again."))
        XCTAssertEqual(reply.drafts["b"], "Roll back first")
        let recorded = await api.recordedReplies
        XCTAssertEqual(recorded.map(\.messageID), ["a", "b"])
    }

    func testLoadedNotificationDetailKeepsTheReturnedThreadReplies() throws {
        let parent = HistoryMessage(id: "q", body: "Ship?", direction: "agent_to_boss",
            status: "replied", priority: "normal", metadata: MessageMetadata(options: ["Ship", "Hold"]),
            createdAt: "2026-10-08T10:00:00Z")
        let answer = HistoryMessage(id: "answer", body: "Hold", direction: "boss_to_agent",
            status: "sent", priority: "normal", replyTo: "q",
            metadata: MessageMetadata(options: [], isAutoDefault: true), createdAt: "2026-10-08T10:01:00Z")
        let view = NotificationMessageDetail(messageID: "stale", settings: try settings(),
            reply: AttentionReplyState(), onReply: { _, _ in nil })
        let detail = view.loadedDetail(parent, replies: [answer])
        XCTAssertEqual(detail.message.id, "q")
        XCTAssertEqual(detail.replies, [answer])
        XCTAssertEqual(MessageThread(message: detail.message, replies: detail.replies).outcome,
            .autoSelected(option: "Hold"))
    }

    func testOpenSheetShowsTheDirectAnswerWhenAnotherDeviceClosesTheQuestion() throws {
        let message = AttentionTestSupport.ask(id: "q", options: ["Retry", "Later"])
        let overview = OverviewStore()
        overview.update(history: [message], live: nil, requiredInputs: [message], requiredInputLoaded: true)
        let view = NotificationMessageDetail(messageID: "stale", settings: try settings(),
            reply: AttentionReplyState(), overview: overview, onReply: { _, _ in nil })
        let open = view.loadedDetail(message)
        XCTAssertTrue(open.choosesInFooter)
        XCTAssertFalse(open.needsDecisionRefresh)

        let answer = HistoryMessage(id: "answer", body: "Retry", direction: "boss_to_agent",
            status: "sent", priority: "normal", replyTo: "q", metadata: MessageMetadata(
                options: [], source: "macos"), createdAt: AttentionTestSupport.iso(.now))
        let unrelated = HistoryMessage(id: "other", body: "Later", direction: "boss_to_agent",
            status: "sent", priority: "normal", replyTo: "other-question",
            createdAt: AttentionTestSupport.iso(.now.addingTimeInterval(1)))
        overview.update(history: [message, unrelated], live: nil, requiredInputLoaded: true)
        XCTAssertFalse(view.loadedDetail(message).choosesInFooter)
        XCTAssertTrue(view.loadedDetail(message).replies.isEmpty)
        XCTAssertTrue(view.loadedDetail(message).needsDecisionRefresh)

        overview.update(history: [message, answer, unrelated], live: nil, requiredInputLoaded: true)
        let sheet = view.loadedDetail(message)
        XCTAssertFalse(sheet.choosesInFooter)
        XCTAssertEqual(sheet.replies, [answer])
        XCTAssertFalse(sheet.needsDecisionRefresh)
        let outcome = sheet.answerability.outcome(for: sheet.thread, at: .now)
        XCTAssertEqual(outcome, .chosen(option: "Retry", source: "macos"))
        XCTAssertEqual(HistoryOptionSelection.symbol("Retry", outcome: outcome), "checkmark.circle.fill")
        XCTAssertEqual(HistoryOptionSelection.symbol("Later", outcome: outcome), "circle")
    }

    func testRecordedChoiceOverridesStaleOpenListAndDoesNotDuplicateItsReply() async throws {
        let message = AttentionTestSupport.ask(id: "q", options: ["Retry", "Later"])
        let answer = HistoryMessage(id: "answer", body: "Later", direction: "boss_to_agent",
            status: "sent", priority: "normal", replyTo: "q", createdAt: AttentionTestSupport.iso(.now))
        let overview = OverviewStore()
        overview.update(history: [message, answer], live: nil, requiredInputs: [message],
            requiredInputLoaded: true)
        let view = NotificationMessageDetail(messageID: "q", settings: try settings(),
            reply: AttentionReplyState(), overview: overview, onReply: { _, _ in
                XCTFail("A recorded answer must not be submitted twice")
                return nil
            })
        let sheet = view.loadedDetail(message, replies: [answer])
        XCTAssertFalse(sheet.choosesInFooter)
        XCTAssertEqual(sheet.replies, [answer])
        XCTAssertEqual(sheet.answerability.state(for: "q"), .closed)
        let feedback = await sheet.onChoose("Retry")
        XCTAssertEqual(feedback, .alreadyResolved)
    }

    func testLaterDescendantsCannotReplaceTheDirectAnswerOrInventASelection() throws {
        let question = AttentionTestSupport.ask(id: "q", options: ["Retry", "Later"])
        let answer = HistoryMessage(id: "answer", body: "Please wait", direction: "boss_to_agent",
            status: "sent", priority: "normal", replyTo: "q", createdAt: AttentionTestSupport.iso(.now))
        let followUp = HistoryMessage(id: "follow", body: "Retry", direction: "agent_to_boss",
            status: "sent", priority: "normal", replyTo: "q",
            createdAt: AttentionTestSupport.iso(.now.addingTimeInterval(2)))
        let nested = HistoryMessage(id: "nested", body: "Later", direction: "boss_to_agent",
            status: "sent", priority: "normal", replyTo: "follow",
            createdAt: AttentionTestSupport.iso(.now.addingTimeInterval(3)))
        let view = NotificationMessageDetail(messageID: "q", settings: try settings(),
            reply: AttentionReplyState(), onReply: { _, _ in nil })
        let replies = [answer, followUp, nested]
        let sheet = view.loadedDetail(question, replies: replies)
        XCTAssertEqual(sheet.replies, replies)
        XCTAssertEqual(sheet.thread.outcome, .replied(text: "Please wait", source: nil))
        XCTAssertFalse(sheet.needsDecisionRefresh)
    }

    func testLiveTimeoutDefaultUpdatesAnOpenSheetWithoutInventingAManualChoice() throws {
        let question = AttentionTestSupport.ask(id: "q", options: ["Retry", "Later"], defaultOption: "Later")
        let expired = AttentionTestSupport.ask(id: "q", options: question.options,
            defaultOption: "Later", isExpired: true, status: "expired")
        let overview = OverviewStore()
        overview.update(history: [expired], live: nil)
        let view = NotificationMessageDetail(messageID: "q", settings: try settings(),
            reply: AttentionReplyState(), overview: overview, onReply: { _, _ in nil })
        let sheet = view.loadedDetail(question)
        XCTAssertEqual(sheet.thread.outcome, .autoSelected(option: "Later"))
        XCTAssertEqual(HistoryOptionSelection.symbol("Later", outcome: sheet.thread.outcome),
            "clock.arrow.circlepath")
        XCTAssertFalse(sheet.needsDecisionRefresh)
    }

    /// Builds the notification detail with a stale requested id, then sends through the
    /// loaded HistoryMessageDetail's own callback, as its composer and choice buttons do.
    private func send(
        _ text: String, to id: MessageID, flow: OptionFlowStore, reply: AttentionReplyState
    ) async throws -> ReplyFeedback? {
        let message = try XCTUnwrap(flow.historyMessages.first { $0.id == id })
        let view = NotificationMessageDetail(messageID: "stale-notification-id", settings: try settings(),
            reply: reply, overview: loadedOverview(flow), onReply: flow.answer)
        let detail = view.loadedDetail(message)
        var feedback: ReplyFeedback?
        await reply.send(text, for: detail.message.id) { text, _ in
            feedback = await detail.onChoose(text)
            return feedback
        }
        return feedback
    }

    private func loadedOverview(_ flow: OptionFlowStore) -> OverviewStore {
        let overview = OverviewStore()
        overview.update(history: flow.historyMessages, live: flow.activeMessage,
            requiredInputs: flow.historyMessages, requiredInputLoaded: true)
        return overview
    }

    private func connected(_ api: OutcomeScriptAPI) async throws -> OptionFlowStore {
        let flow = OptionFlowStore(reconnectDelay: .seconds(60))
        flow.connect(api: api)
        try await waitForCondition { flow.historyState == .loaded }
        return flow
    }

    private func settings() throws -> AppSettings {
        let suiteName = "NotificationReplyE2ETests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }
        return AppSettings(defaults: defaults, keychain: EmptyTokenStore())
    }
}

private struct EmptyTokenStore: TokenStoring {
    func read() throws -> String? { nil }
    func write(_ token: String) throws {}
}
