// Verifies session pinning, deterministic activity order and standalone update boundaries.
// Dependencies: XCTest, HibossKit and the app's pure SessionThreads presentation model.

import HibossKit
import XCTest
@testable import HiBoss

final class SessionThreadsTests: XCTestCase {
    func testPinKeepsAnOpenableRowWhenRecentHistoryNoLongerContainsTheSession() throws {
        let directory = SessionDirectory(history: [], now: .now)
        let pin = SessionPin(id: "older-session", label: "Release", branch: "main")
        let stored = try JSONDecoder().decode([SessionPin].self, from: JSONEncoder().encode([pin]))
        let groups = SessionListGroups(directory, pins: stored)
        let row = try XCTUnwrap(groups.pinned.first)
        XCTAssertEqual(row.route, SessionRoute(id: "older-session", label: "Release"))
        XCTAssertEqual(groups.all.map(\.id), ["older-session"])
        XCTAssertNil(row.summary)
        XCTAssertTrue(SessionListGroups(directory, pins: []).all.isEmpty)
    }

    func testLateFollowupKeepsItsOwnPlaceAndReactionLeavesMessagesInSendOrder() {
        let root = message("root", at: 0, options: ["Ship", "Hold"])
        let reply = message("reply", at: 10, parent: "root", boss: true)
        let followup = message("followup", at: 20, parent: "reply", reactionAt: 100)
        let other = message("other", at: 15, agent: "other")
        let layout = SessionThreads(messages: [root, other, followup, reply], isOpen: { _ in true })
        XCTAssertTrue(layout.needsYou.isEmpty)
        XCTAssertEqual(layout.conversation.map(\.id.rawValue), ["root", "other"])
        XCTAssertEqual(layout.conversation[0].threads[0].entries.map(\.id.rawValue), ["reply", "followup"])
        XCTAssertEqual(layout.conversation[0].entries.map(\.id.rawValue), ["reply"])
        XCTAssertEqual(layout.rows.map(\.id).filter { !$0.hasPrefix("day-") },
                       ["card-root", "card-other", "entry-followup"])
        XCTAssertEqual(layout.latestID, "followup")
    }

    func testNeedsYouUsesDeadlineThenOldestAndExcludesAnsweredOrClosed() {
        let older = message("older", at: 0, options: ["Yes"], deadline: 800)
        let urgent = message("urgent", at: 20, options: ["Yes"], deadline: 700)
        let later = message("later", at: 30, options: ["Yes"], deadline: 800)
        let noDeadline = message("no-deadline", at: 0, options: ["Yes"])
        let closed = message("closed", at: 0, options: ["Yes"])
        let answered = message("answered", at: 0, options: ["Yes"])
        let reply = message("reply", at: 40, parent: "answered", boss: true)
        let layout = SessionThreads(messages: [later, closed, urgent, answered, noDeadline, reply, older],
                                    isOpen: { $0.rawValue != "closed" })
        XCTAssertEqual(layout.needsYou.map(\.id.rawValue), ["urgent", "older", "later", "no-deadline"])
        XCTAssertEqual(Set(layout.conversation.map(\.id.rawValue)), ["closed", "answered"])
    }

    func testEqualActivityAndIdenticalRefreshAreStableEvenWithReorderedInput() {
        let first = message("a", at: 0, agent: "a")
        let second = message("b", at: 0, agent: "b")
        let original = SessionThreads(messages: [second, first], isOpen: { _ in false })
        let refreshed = SessionThreads(messages: [first, second], isOpen: { _ in false })
        XCTAssertEqual(original.conversation, refreshed.conversation)
        XCTAssertEqual(original.conversation.map(\.id.rawValue), ["a", "b"])
    }

    func testConsecutiveUpdatesMergeAtTenMinutesButDecisionsAndOtherAgentsBreakRuns() {
        let first = message("a", at: 0)
        let second = message("b", at: 600)
        let third = message("c", at: 1201)
        let decision = message("d", at: 1250, options: ["Yes"])
        let fourth = message("e", at: 1300)
        let other = message("f", at: 1350, agent: "other")
        let fifth = message("g", at: 1400)
        let cards = SessionThreads(messages: [first, second, third, decision, fourth, other, fifth],
                                   isOpen: { _ in true }).conversation
        XCTAssertEqual(cards.map { $0.threads.map(\.id.rawValue) }, [["a", "b"], ["c"], ["e"], ["f"], ["g"]])
    }

    func testSameSecondCachedReplyChainPreservesCausality() {
        let root = message("question", at: 0)
        let child = message("z-answer", at: 0, parent: "question", boss: true)
        let grandchild = message("a-followup", at: 0, parent: "z-answer")
        let layout = SessionThreads(messages: [grandchild, child, root]) { _ in false }
        XCTAssertEqual(layout.conversation.first?.entries.map(\.id), [child.id, grandchild.id])
    }

    func testDetailsRequireEvidenceBeyondVisibleBody() {
        XCTAssertFalse(SessionThreads.hasDetails(message("a", at: 0)))
        let repeated = MessageMetadata(options: [], content: "Body")
        XCTAssertFalse(SessionThreads.hasDetails(message("b", at: 0, metadata: repeated)))
        let content = MessageMetadata(options: [], content: "More context")
        XCTAssertTrue(SessionThreads.hasDetails(message("c", at: 0, metadata: content)))
        let files = MessageMetadata(options: [], files: ["report.md"])
        XCTAssertTrue(SessionThreads.hasDetails(message("d", at: 0, metadata: files)))
        let inlineImage = MessageMetadata(options: [], fileURL: "https://example.com/image.png")
        XCTAssertFalse(SessionThreads.hasDetails(message("e", at: 0, metadata: inlineImage)))
    }

    func testLiveMessagesJoinHistoryWithoutDuplicatesAndKeepAncestry() {
        let root = message("root", at: 0)
        let event = SessionEvent(id: "event", sessionId: "session", sequence: 1, kind: "message",
                                 direction: "agent_to_boss", actorName: "agent", messageId: "entry",
                                 payload: .object(["body": .string("Followup"), "reply_to": .string("root")]),
                                 createdAt: base.addingTimeInterval(10).ISO8601Format())
        let joined = SessionThreadMessages.messages(
            sessionID: "session", history: [root], events: [event, event])
        XCTAssertEqual(joined.count, 2)
        XCTAssertEqual(MessageThread.fold(joined).first?.entries.map(\.id.rawValue), ["entry"])
    }

    func testRequiredInputPinsDecisionWhenTranscriptOnlyHasItsBody() {
        let live = message("live", at: 0, options: ["A", "B", "C"])
        let pending = message("pending", at: 10, options: ["Yes"])
        let foreign = HistoryMessage(id: "foreign", body: "Other session", direction: "agent_to_boss",
                                     status: "delivered", priority: "high", createdAt: base.ISO8601Format(),
                                     sessionId: "other")
        let event = SessionEvent(id: "event", sessionId: "session", sequence: 1, kind: "message",
                                 direction: "agent_to_boss", actorName: "agent", messageId: "live",
                                 payload: .object(["body": .string(live.body)]), createdAt: live.createdAt)
        let joined = SessionThreadMessages.messages(sessionID: "session", history: [], events: [event],
                                                    requiredInputs: [live, pending, foreign])
        let layout = SessionThreads(messages: joined, isOpen: { _ in true })
        XCTAssertEqual(layout.needsYou.map(\.message), [live, pending])
        XCTAssertTrue(layout.conversation.isEmpty)
    }

    @MainActor
    func testClosedHistoryWinsOverRetainedRequiredInputs() {
        for status in ["replied", "resolved", "withdrawn"] {
            for options in [[], ["Yes"]] {
                let closed = HistoryMessage(id: "closed", body: "Choose?", direction: "agent_to_boss",
                                            status: status, priority: "normal", mode: "blocking",
                                            metadata: MessageMetadata(options: options),
                                            createdAt: base.ISO8601Format(), sessionId: "session")
                let open = message("closed", at: 0, options: ["Yes"])
                let store = InboxStore(decisionAlertsEnabled: false)
                store.history = [closed]
                store.requiredInputs = [open]
                store.requiredInputLoaded = true
                let joined = SessionThreadMessages.messages(sessionID: "session", history: [closed],
                                                            events: [], requiredInputs: [open])
                XCTAssertEqual(joined, [closed], status)
                XCTAssertEqual(store.answerability(for: closed.id), .closed, status)
                XCTAssertTrue(SessionThreads(messages: joined, isOpen: { _ in true }).needsYou.isEmpty)
                XCTAssertTrue(SessionReplyTarget.eligible(events: [], store: store, messages: joined).isEmpty)
            }
        }
    }

    func testExplicitlyScopedFollowupDoesNotImportAnotherSessionsRoot() {
        let root = message("root", at: 0, options: ["Yes"])
        let entry = HistoryMessage(id: "foreign", body: "Other session", direction: "agent_to_boss",
                                   status: "delivered", priority: "normal", replyTo: "root",
                                   createdAt: base.ISO8601Format(), sessionId: "other")
        let history = [entry, root]
        XCTAssertEqual(SessionThreadMessages.messages(sessionID: "other", history: history, events: []),
                       [entry])
        XCTAssertEqual(SessionThreadMessages.messages(sessionID: "session", history: history, events: []),
                       [root])
    }

    @MainActor
    func testDuplicateLiveEventsOfferOneReplyTargetAtLatestSequence() {
        let ask = message("ask", at: 0, options: ["Yes"])
        let store = InboxStore(decisionAlertsEnabled: false)
        store.requiredInputLoaded = true
        store.requiredInputs = [ask, ask]
        let events = [3, 1].map { sequence in
            SessionEvent(id: "event-\(sequence)", sessionId: "session", sequence: sequence, kind: "message",
                         direction: "agent_to_boss", actorName: "agent", messageId: "ask",
                         payload: .object(["body": .string(ask.body)]), createdAt: ask.createdAt)
        }
        let joined = SessionThreadMessages.messages(sessionID: "session", history: [], events: events,
                                                    requiredInputs: store.requiredInputs)
        XCTAssertEqual(joined, [ask])
        let targets = SessionReplyTarget.eligible(events: events, store: store, messages: joined)
        XCTAssertEqual(targets.map(\.id), [ask.id])
        XCTAssertEqual(targets.map(\.sequence), [3])
    }

    func testUnscopedRepliesStayWithTheirLoadedSessionRoot() {
        let root = message("root", at: 0)
        let reply = HistoryMessage(id: "reply", body: "Yes", direction: "boss_to_agent",
                                   status: "sent", priority: "normal", replyTo: "root",
                                   createdAt: base.addingTimeInterval(10).ISO8601Format())
        let joined = SessionThreadMessages.messages(
            sessionID: "session", history: [reply, root], events: [])
        XCTAssertEqual(joined.map(\.id.rawValue), ["root", "reply"])
    }

    func testBlockingTextDecisionIsPinnedUntilAnswered() {
        let ask = HistoryMessage(id: "ask", body: "Which name?", direction: "agent_to_boss",
                                 status: "delivered", priority: "normal", mode: "blocking",
                                 createdAt: base.ISO8601Format(), sessionId: "session")
        let pinned = SessionThreads(messages: [ask], isOpen: { _ in true })
        XCTAssertEqual(pinned.needsYou.map(\.id), [ask.id])
        XCTAssertTrue(SessionThreads(messages: [ask], isOpen: { _ in false }).needsYou.isEmpty)
    }

    func testNoteSeparatesStandaloneUpdatesInTheirSendOrder() {
        let first = message("first", at: 0)
        let last = message("last", at: 540)
        let question = note("question", at: base.addingTimeInterval(120).ISO8601Format())
        let layout = SessionThreads(messages: [last, first], notes: [question], isOpen: { _ in false })
        let rows = layout.rows.map(\.id).filter { !$0.hasPrefix("day-") }
        XCTAssertEqual(rows, ["card-first", "note-question", "card-last"])
    }

    func testNotesShareLocalDayGroupsInSendOrder() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 7 * 3600))
        let now = try XCTUnwrap(ISODate.parse("2026-11-03T00:47:00+07:00"))
        let reply = HistoryMessage(id: "reply", body: "Reply", direction: "agent_to_boss",
                                   status: "delivered", priority: "normal",
                                   createdAt: "2026-11-02T16:06:00+07:00")
        let today = HistoryMessage(id: "today", body: "Today", direction: "agent_to_boss",
                                   status: "delivered", priority: "normal",
                                   createdAt: "2026-11-03T00:10:00+07:00")
        let notes = [note("17", at: "2026-11-02T17:00:00+07:00"),
                     note("16", at: "2026-11-02T16:00:00+07:00"),
                     note("today", at: "2026-11-03T00:30:00+07:00"),
                     note("old", at: "2026-11-01T23:00:00+07:00")]
        let rows = SessionThreads(messages: [reply, today], notes: notes, calendar: calendar) { _ in false }.rows
        var groups: [[String]] = []
        var days: [Date] = []
        for row in rows {
            switch row {
            case let .day(date):
                days.append(date)
                groups.append([])
            case let .note(note):
                guard !groups.isEmpty else { return XCTFail("Note precedes its day heading") }
                groups[groups.count - 1].append("note-" + note.id)
            case let .card(card):
                guard !groups.isEmpty else { return XCTFail("Card precedes its day heading") }
                groups[groups.count - 1].append(card.id.rawValue)
            default: return XCTFail("Unexpected row: \(row.id)")
            }
        }
        XCTAssertEqual(days, [-2, -1, 0].compactMap {
            calendar.date(byAdding: .day, value: $0, to: calendar.startOfDay(for: now))
        })
        XCTAssertEqual(groups, [["note-old"], ["note-16", "reply", "note-17"], ["today", "note-today"]])
    }

    func testPreviewReadsTheDetailsProseAndSkipsTablesCodeAndTheRepeatedTitle() {
        let details = """
        ## Evidence

        | State | Count |
        |---|---|
        | running | 9 |

        - The wall hides **lapsed** cards.
        ```
        hiboss panel list
        ```
        Nothing ends them.
        """
        let preview = SessionMessagePreview.text(message("m", at: 0, metadata: MessageMetadata(options: [], content: details)))
        XCTAssertEqual(preview, "Evidence\n• The wall hides **lapsed** cards.\nNothing ends them.")
        XCTAssertNil(SessionMessagePreview.text(message("same", at: 0, metadata: MessageMetadata(options: [], content: "Body"))))
        XCTAssertNil(SessionMessagePreview.text(message("table", at: 0,
            metadata: MessageMetadata(options: [], content: "| a | b |\n|---|---|"))))
    }

    func testPreviewDropsARestatedTitleAndKnowsWhenItSaysEverything() {
        let restated = message("r", at: 0, metadata: MessageMetadata(options: [], content: "# Body\n\nShipped to staging."))
        XCTAssertEqual(SessionMessagePreview.text(restated), "Shipped to staging.")
        XCTAssertTrue(SessionMessagePreview.isComplete(restated))
        let long = message("l", at: 0, metadata: MessageMetadata(options: [],
            content: "One.\n\nTwo.\n\nThree.\n\nFour."))
        XCTAssertFalse(SessionMessagePreview.isComplete(long))
        let code = message("c", at: 0, metadata: MessageMetadata(options: [], content: "Run it:\n```\nmake\n```"))
        XCTAssertFalse(SessionMessagePreview.isComplete(code))
    }

    func testPreviewShowsACardAsItsPlaceholderAndOpensTheFullCard() {
        let card = #"{"catalogVersion":1,"spec":{"root":"m","elements":{"m":{"type":"Metric","props":{"label":"p95","value":1},"children":[]}}}}"#
        let content = "Overnight sweep.\n\n```hiboss-card\n\(card)\n```"
        let report = message("k", at: 0, metadata: MessageMetadata(options: [], content: content))
        XCTAssertEqual(SessionMessagePreview.text(report), "Overnight sweep.\n" + MessageCardFences.placeholder("p95"))
        XCTAssertFalse(SessionMessagePreview.isComplete(report), "the card itself only shows in full")
    }

    private func note(_ id: String, at date: String) -> SessionNote {
        SessionNote(id: id, sessionID: "session", agentID: "agent", bossName: "Boss",
                    body: id, status: .pending, createdAt: date)
    }

    private let base = Date(timeIntervalSince1970: 2_000_000_000)

    private func message(_ id: String, at seconds: TimeInterval, parent: String? = nil,
                         boss: Bool = false, agent: String = "agent", options: [String] = [],
                         deadline: TimeInterval? = nil, reactionAt: TimeInterval? = nil,
                         metadata: MessageMetadata? = nil) -> HistoryMessage {
        let reactions = reactionAt.map {
            [MessageReaction(emoji: "👍", actor: .boss, actorID: "boss",
                             createdAt: base.addingTimeInterval($0).ISO8601Format())]
        } ?? []
        return HistoryMessage(id: MessageID(rawValue: id), body: "Body", agentName: agent,
                              direction: boss ? "boss_to_agent" : "agent_to_boss", status: "delivered",
                              priority: "normal", replyTo: parent,
                              metadata: metadata ?? MessageMetadata(options: options, reactions: reactions),
                              expiresAt: deadline.map { base.addingTimeInterval($0).ISO8601Format() },
                              createdAt: base.addingTimeInterval(seconds).ISO8601Format(), sessionId: "session")
    }
}

private extension SessionThreads {
    var conversation: [Card] {
        rows.compactMap { if case let .card(card) = $0 { card } else { nil } }
    }
}
