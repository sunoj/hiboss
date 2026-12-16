// Verifies that the message sheet pins an open decision's choices below the thread, and renders
// the sheet into PNGs for review when HIBOSS_RENDER_DIR is set (a hidden window; nothing on screen).
// Dependencies: XCTest, AppKit, SwiftUI, HibossKit and HibossIsland's HistoryMessageDetail.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class MessageDetailSheetTests: XCTestCase {
    private func decision(_ id: MessageID = "sheet-decision") -> HistoryMessage {
        HistoryMessage(id: id, body: "Turn on Smart Placement for the Worker?", agentName: "ming-claude@Mings-Mac-Mini",
            direction: "agent_to_boss", status: "delivered", priority: "normal",
            metadata: MessageMetadata(options: ["Approve deploy", "Not now"], content: Self.longContent),
            createdAt: "2026-11-30 06:59:42")
    }

    func testOpenDecisionChoosesInTheFooterAndClosedOneKeepsItsOutcomeInline() {
        let reply = AttentionReplyState()
        let message = decision()
        let open = HistoryMessageDetail(message: message, reply: reply,
            answerability: AnswerableDecisions(isLoaded: true, openIDs: [message.id]), onChoose: { _ in nil })
        XCTAssertTrue(open.choosesInFooter)
        let closed = HistoryMessageDetail(message: message, reply: reply,
            answerability: AnswerableDecisions(isLoaded: true, openIDs: []), onChoose: { _ in nil })
        XCTAssertFalse(closed.choosesInFooter)
        let plain = HistoryMessage.fixture(id: "plain", body: "Deployed")
        XCTAssertFalse(HistoryMessageDetail(message: plain, reply: reply,
            answerability: AnswerableDecisions(isLoaded: true, openIDs: ["plain"]), onChoose: { _ in nil }).choosesInFooter)
    }

    func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the sheet for review")
        }
        let message = decision()
        let question = AttentionTestSupport.ask(id: "retry", body: "Try the connection again?",
            options: ["Connected, retry", "Later"], now: .now)
        let answer = HistoryMessage(id: "answer", body: "Connected, retry", direction: "boss_to_agent",
            status: "sent", priority: "normal", replyTo: "retry",
            metadata: MessageMetadata(options: [], source: "ios"), createdAt: AttentionTestSupport.iso(.now))
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let sheet = HistoryMessageDetail(message: message, reply: AttentionReplyState(),
                answerability: AnswerableDecisions(isLoaded: true, openIDs: [message.id]), onChoose: { _ in nil })
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 560),
                styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentViewController = NSHostingController(rootView: NavigationStack { sheet })
            window.setContentSize(NSSize(width: 520, height: 560))
            try await SettingsWindowCapture.write(window, directory: directory, name: "message-sheet-\(name)")
            let result = HistoryMessageDetail(message: question, reply: AttentionReplyState(),
                answerability: AnswerableDecisions(isLoaded: true, openIDs: []),
                onChoose: { _ in nil }, replies: [answer])
            window.contentViewController = NSHostingController(rootView: NavigationStack { result })
            window.setContentSize(NSSize(width: 360, height: 340))
            try await SettingsWindowCapture.write(window, directory: directory,
                name: "message-sheet-answered-\(name)")
            window.close()
        }
    }

    private static let longContent = """
    **Measured:** one minute of production traffic, server time when opening a card or message.

    - Card detail `GET /api/panels/:id`: 917 ms (up to 1.2 s), CPU 6 ms
    - Card subscription `POST /api/panel-connections`: 527 ms, CPU 3 ms
    - Ordinary endpoints: 270–350 ms, CPU 1–2 ms

    Almost all the time is waiting on the database: one round trip per SQL statement.

    **Change:** turn on Smart Placement so the Worker runs next to D1.

    **Risk:** it takes 15–30 minutes to analyse traffic before it applies.

    **Rollback:** remove the setting and redeploy, or return to the current version.

    **Verification:** capture another minute of traffic and compare with the table above.
    """
}
