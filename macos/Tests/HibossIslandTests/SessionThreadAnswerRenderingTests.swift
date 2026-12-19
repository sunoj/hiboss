// Off-window regression: an answered or dismissed decision leaves Needs you and renders in place.
// Exports: SessionThreadAnswerRenderingTests; no desktop windows are opened.
// Dependencies: AppKit, SwiftUI, Vision, SessionThreadFixtures, and the session thread view.

import AppKit
import HibossKit
import SwiftUI
import Vision
import XCTest
@testable import HibossIsland

@MainActor
final class SessionThreadAnswerRenderingTests: XCTestCase {
    func testAnsweringUpdatesTheSameHostLikeAFreshRender() throws {
        let now = Date.now
        let open = SessionThreadFixtures.history(now: now)
        let answered = open.map { $0.id.rawValue == "open" ? replied($0) : $0 } + [HistoryMessage(
            id: MessageID(rawValue: "open-reply"), body: "Focused checks", agentName: "Build Agent",
            direction: "boss_to_agent", status: "sent", priority: "normal", replyTo: "open",
            createdAt: AttentionTestSupport.iso(now), targetSessionId: "thread-demo")]
        let host = NSHostingView(rootView: view(OverviewSnapshot(history: open, live: nil, now: now,
            requiredInputs: open.filter { $0.id.rawValue == "open" }, requiredInputLoaded: true)))
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 1400)
        _ = try text(of: host)
        let answeredSnapshot = OverviewSnapshot(history: answered, live: nil, now: now,
            requiredInputs: [], requiredInputLoaded: true)
        XCTAssertEqual(answeredSnapshot.answerability.state(for: "open"), .closed)
        host.rootView = view(answeredSnapshot)
        let updated = try text(of: host)
        let fresh = NSHostingView(rootView: view(answeredSnapshot))
        fresh.frame = host.frame
        let rerendered = try text(of: fresh)
        XCTAssertEqual(updated, rerendered, "the answered decision kept its open card")
    }

    /// The session thread offers one Dismiss beside Write a reply, and a dismissed ask names its
    /// reason instead of a chosen option or the server's English body.
    func testOpenAskOffersOneDismissAndADismissedAskSaysSo() throws {
        let now = Date.now
        let open = SessionThreadFixtures.history(now: now)
        let openText = try text(of: host(OverviewSnapshot(history: open, live: nil, now: now,
            requiredInputs: open.filter { $0.id.rawValue == "open" }, requiredInputLoaded: true)))
        let dismissControls = openText.filter { $0.contains("Dismiss") && !$0.contains("Dismissed") }
        XCTAssertEqual(dismissControls.count, 1, "\(openText)")
        XCTAssertTrue(openText.contains { $0.contains("Write a reply") }, "\(openText)")

        let dismissed = open.map { $0.id.rawValue == "open" ? replied($0) : $0 } + [HistoryMessage(
            id: MessageID(rawValue: "open-dismissal"), body: DismissReason.noneFit.replyBody,
            agentName: "Build Agent", direction: "boss_to_agent", status: "sent", priority: "normal",
            replyTo: "open", metadata: MessageMetadata(options: [], source: "macos", dismissed: .noneFit),
            createdAt: AttentionTestSupport.iso(now), targetSessionId: "thread-demo")]
        let closedText = try text(of: host(OverviewSnapshot(history: dismissed, live: nil, now: now,
            requiredInputs: [], requiredInputLoaded: true))).joined(separator: "\n")
        XCTAssertTrue(closedText.contains(DismissReason.noneFit.outcomeTitle), closedText)
        XCTAssertFalse(closedText.contains("No option was chosen"), closedText)
        XCTAssertFalse(closedText.contains("You chose"), closedText)
    }

    private func host(_ snapshot: OverviewSnapshot) -> NSHostingView<AnyView> {
        let host = NSHostingView(rootView: AnyView(view(snapshot)
            .environment(\.askDismiss, AskDismissAction { _, _ in nil })))
        host.frame = NSRect(x: 0, y: 0, width: 900, height: 1400)
        return host
    }

    private func replied(_ message: HistoryMessage) -> HistoryMessage {
        HistoryMessage(id: message.id, body: message.body, agentName: message.agentName,
            direction: message.direction, status: "replied", priority: message.priority,
            replyTo: message.replyTo, metadata: message.metadata, expiresAt: message.expiresAt,
            createdAt: message.createdAt, sessionId: message.sessionId, sessionLabel: message.sessionLabel)
    }

    private func view(_ snapshot: OverviewSnapshot) -> AnyView {
        AnyView(SessionThreadView(
            context: SessionContext(id: "thread-demo", snapshot: snapshot, inventory: SessionInventory()),
            flow: OptionFlowStore(), reply: AttentionReplyState(), connection: .connected,
            onChoose: { _, _ in nil })
            .background(TodayStyle.ground)
            .frame(width: 900, height: 1400))
    }

    private func text(of host: NSHostingView<AnyView>) throws -> [String] {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        let request = VNRecognizeTextRequest()
        request.recognitionLanguages = ["en-US"]
        try TextRecognitionCapability.perform(request,
            on: VNImageRequestHandler(cgImage: try XCTUnwrap(bitmap.cgImage)))
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
    }
}
