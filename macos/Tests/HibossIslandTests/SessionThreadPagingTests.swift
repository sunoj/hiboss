// The session thread draws its newest messages and earlier pages on request, cut at messages.
// Exports: SessionThreadPagingTests. Dependencies: XCTest, HibossKit, SessionThreadWindow.

import HibossKit
import XCTest
@testable import HibossIsland

final class SessionThreadPagingTests: XCTestCase {
    private let now = ISODate.parse("2026-10-15T12:00:00Z")!
    private let page = SessionThreadWindow.page

    func testALongSessionOpensOnItsNewestPage() {
        let cards = presentation(separate(page + 10)).conversation
        let drawn = SessionThreadWindow.opening("session", cards: cards).cards(cards)
        XCTAssertEqual(drawn.shown.flatMap(\.members).first?.id.rawValue, "m10")
        XCTAssertEqual(drawn.shown.flatMap(\.members).count, page)
        XCTAssertEqual(drawn.hidden, 10)
    }

    func testEarlierAddsAPageAndStopsAtTheStart() {
        let cards = presentation(separate(page + 10)).conversation
        let earlier = SessionThreadWindow.opening("session", cards: cards).earlier(in: cards)
        XCTAssertEqual(earlier.cards(cards).hidden, 0)
        XCTAssertEqual(earlier.cards(cards).shown.flatMap(\.members).count, page + 10)
    }

    func testAShortSessionDrawsEverything() {
        let cards = presentation(separate(page)).conversation
        let window = SessionThreadWindow.opening("session", cards: cards)
        XCTAssertEqual(window.first?.rawValue, "m0")
        XCTAssertEqual(window.cards(cards).shown.count, page)
        XCTAssertEqual(window.cards(cards).hidden, 0)
    }

    /// Older history that loads after a short session opened waits behind the button.
    func testHistoryLoadedAfterOpeningStaysBehindTheButton() {
        let all = separate(page + 20)
        let window = SessionThreadWindow.opening("session", cards: presentation(Array(all.suffix(10))).conversation)
        let drawn = window.cards(presentation(all).conversation)
        XCTAssertEqual(drawn.shown.flatMap(\.members).count, 10)
        XCTAssertEqual(drawn.hidden, page + 10)
    }

    /// Consecutive updates merge into one card; the window cuts inside it.
    func testACutInsideMergedUpdatesKeepsTheLaterUpdates() {
        let updates = (0..<(page + 20)).map { message("u\($0)", minute: $0) }
        let cards = presentation(updates).conversation
        XCTAssertEqual(cards.count, 1)
        let drawn = SessionThreadWindow.opening("session", cards: cards).cards(cards)
        XCTAssertEqual(drawn.shown.first?.threads.first?.id.rawValue, "u20")
        XCTAssertEqual(drawn.shown.first?.isContinuation, false)
        XCTAssertEqual(drawn.shown.flatMap(\.members).count, page)
        XCTAssertEqual(drawn.hidden, 20)
    }

    /// A cut inside one thread's replies keeps the later replies as a continuation of that thread.
    func testACutInsideRepliesBecomesAContinuation() {
        let root = message("root", minute: 0)
        let replies = (1...(page + 10)).map { message("r\($0)", minute: $0, parent: "root") }
        let cards = presentation([root] + replies).conversation
        XCTAssertEqual(cards.count, 1)
        let drawn = SessionThreadWindow.opening("session", cards: cards).cards(cards)
        XCTAssertEqual(drawn.shown.first?.isContinuation, true)
        XCTAssertEqual(drawn.shown.first?.threads.first?.id, root.id)
        XCTAssertEqual(drawn.shown.first?.entries.first?.id.rawValue, "r11")
        XCTAssertEqual(drawn.hidden, 11)
    }

    /// Messages that arrive after opening join the end; the older ones stay where the reader is.
    func testArrivalsKeepTheOpeningStart() {
        let window = SessionThreadWindow.opening("session", cards: presentation(separate(page + 10)).conversation)
        let drawn = window.cards(presentation(separate(page + 15)).conversation)
        XCTAssertEqual(drawn.hidden, 10)
        XCTAssertEqual(drawn.shown.flatMap(\.members).count, page + 5)
    }

    /// The start is now pinned above the conversation: the newest page is drawn, never everything.
    func testAStartThatLeftTheConversationFallsBackToTheNewestPage() throws {
        let asks = separate(page + 10, decisions: true)
        let window = SessionThreadWindow.opening("session", cards: presentation(asks).conversation)
        let pinned = try XCTUnwrap(asks.first { $0.id == window.first })
        let cards = presentation(asks, open: [pinned]).conversation
        XCTAssertEqual(window.cards(cards).shown.flatMap(\.members).count, page)
        let earlier = window.earlier(in: cards)
        XCTAssertEqual(earlier.cards(cards).shown.flatMap(\.members).count, page + 9,
                       "Show earlier does nothing after the start was pinned")
    }

    /// Messages far enough apart that each is its own card.
    private func separate(_ count: Int, decisions: Bool = false) -> [HistoryMessage] {
        (0..<count).map { message("m\($0)", minute: $0 * 15, decision: decisions) }
    }

    private func presentation(_ messages: [HistoryMessage],
                              open: [HistoryMessage] = []) -> SessionThreadLogic {
        SessionThreadLogic(threads: MessageThread.fold(messages),
            answerability: AnswerableDecisions(isLoaded: true, openIDs: Set(open.map(\.id))), now: now)
    }

    private func message(_ id: String, minute: Int, parent: String? = nil,
                         decision: Bool = false) -> HistoryMessage {
        HistoryMessage(id: MessageID(rawValue: id), body: id, agentName: "Agent",
            direction: "agent_to_boss", status: "delivered", priority: "normal", replyTo: parent,
            metadata: decision ? MessageMetadata(options: ["Ship", "Wait"]) : nil,
            createdAt: AttentionTestSupport.iso(now.addingTimeInterval(Double(minute - 60) * 60)),
            sessionId: "session")
    }
}
