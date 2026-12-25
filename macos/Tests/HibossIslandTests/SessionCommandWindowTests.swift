// Drives the session composer's command list with real key events in native windows.
// Exports: SessionCommandWindowTests; optional light/dark PNG evidence through HIBOSS_V4_SNAPSHOTS.
// Dependencies: XCTest, AppKit, SwiftUI, WindowInput, SessionCommandService and production session components.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SessionCommandWindowTests: XCTestCase {
    private let offered = [
        SessionCommand(name: "return", description: "Return the current result"),
        SessionCommand(name: "ai", description: "Ask the model", input: .init(hint: "translate …", isRequired: true)),
    ]

    func testTypingASlashPicksWithTheKeyboardAndSendsASignedCommandNotAReply() async throws {
        let service = SessionCommandService(offered: offered)
        let reply = AttentionReplyState()
        var refreshes = 0
        let (window, host) = show(composer([message()], reply, service, onSent: { refreshes += 1 }))
        defer { window.close() }
        try await waitForCondition { reply.commandDrafts["session"]?.menu.offered.count == 2 }
        try await type("/", in: window, host)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/" }
        try await settle(host)
        try write(host, name: "session-commands-list-light")
        window.press(.downArrow)
        window.press(.return)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/ai " }
        try await settle(host)
        try write(host, name: "session-commands-hint-light")
        try await insert("translate this", in: window)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/ai translate this" }
        XCTAssertEqual(reply.drafts.values.filter { !$0.isEmpty }, [], "History must not see the command")
        try await window.sendShortcut()
        try await waitForCondition { refreshes == 1 }
        let sent = await service.sent
        XCTAssertEqual(sent, ["/ai translate this"])
        XCTAssertEqual(reply.commandDrafts["session"]?.text, "")
    }

    func testASessionWithoutAMessageStillTakesCommands() async throws {
        let service = SessionCommandService(offered: offered)
        let reply = AttentionReplyState()
        let (window, host) = show(composer([], reply, service), scheme: .dark)
        defer { window.close() }
        try await waitForCondition { self.fields(host).first?.isEnabled == true }
        try await type("/ret", in: window, host)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/ret" }
        try await settle(host)
        try write(host, name: "session-commands-list-dark")
        window.press(.escape)
        try await window.sendShortcut(expectHandled: false)
        window.press(.return)
        try await settle(host)
        XCTAssertEqual(reply.commandDrafts["session"]?.text, "/ret", "a closed list leaves Return alone")
        try await insert("urn", in: window)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/return" }
        try await window.sendShortcut()
        try await waitForCondition { reply.commandDrafts["session"]?.text == "" }
        let sent = await service.sent
        XCTAssertEqual(sent, ["/return"])
    }

    func testAClickInTheListAboveTheComposerChooses() async throws {
        let reply = AttentionReplyState()
        let (window, host) = show(composer([message()], reply, SessionCommandService(offered: offered)))
        defer { window.close() }
        try await waitForCondition { reply.commandDrafts["session"]?.menu.offered.count == 2 }
        try await type("/", in: window, host)
        try await settle(host)
        let field = try XCTUnwrap(fields(host).first)
        let frame = field.convert(field.bounds, to: nil)
        // Above the field: the 12-point padding and the caption, then the list's last row.
        window.click(at: NSPoint(x: frame.minX + 40, y: frame.maxY + 50))
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/ai " }
    }

    func testALongListScrollsToTheKeyboardChoiceAndLeavesTheFieldVisible() async throws {
        let many = (1...20).map { SessionCommand(name: "run-\($0)", description: "Run step \($0)") }
        let reply = AttentionReplyState()
        let (window, host) = show(composer([message()], reply, SessionCommandService(offered: many)))
        defer { window.close() }
        try await waitForCondition { reply.commandDrafts["session"]?.menu.offered.count == 20 }
        try await type("/", in: window, host)
        try await waitForCondition { self.scrollViews(host).contains { $0.frame.height < 200 } }
        try await settle(host)
        let list = try XCTUnwrap(scrollViews(host).first { $0.frame.height < 200 })
        XCTAssertEqual(list.documentVisibleRect.minY, 0, accuracy: 1)
        for _ in 0..<11 { window.press(.downArrow) }
        try await waitForCondition { list.documentVisibleRect.minY > 50 }
        try await settle(host)
        try write(host, name: "session-commands-long-light")
        let field = try XCTUnwrap(fields(host).first)
        XCTAssertGreaterThanOrEqual(list.convert(list.bounds, to: nil).minY,
                                    field.convert(field.bounds, to: nil).maxY, "the list must not cover the field")
        window.press(.return)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/run-12" }
    }

    /// The composer pins its target while text exists; commands must neither break nor keep that pin.
    func testANewMessageDoesNotRetargetADraftAndACommandReleasesTheTarget() async throws {
        let service = SessionCommandService(offered: offered)
        let reply = AttentionReplyState()
        var receipts: [RecordedReply] = []
        let choose: (String, MessageID) async -> ReplyFeedback? = { text, id in
            receipts.append(RecordedReply(messageID: id, choice: text))
            return nil
        }
        let old = message(), new = message("newer", at: 60)
        let (window, host) = show(composer([old], reply, service, onChoose: choose))
        defer { window.close() }
        try await waitForCondition { reply.commandDrafts["session"]?.menu.offered.count == 2 }
        try await type("/gone", in: window, host)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/gone" }
        // The session is closed and opened again, so the composer's own state is lost.
        host.rootView = AnyView(EmptyView())
        try await settle(host)
        update(host, composer([old, new], reply, service, onChoose: choose))
        try await waitForCondition { self.fields(host).first?.stringValue == "/gone" }
        try await window.sendShortcut()
        try await waitForCondition { receipts.count == 1 && reply.commandDrafts["session"]?.text == "" }
        XCTAssertEqual(receipts.last, RecordedReply(messageID: old.id, choice: "/gone"))

        try await type("/return", in: window, host)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/return" }
        let newest = message("newest", at: 120)
        update(host, composer([old, new, newest], reply, service, onChoose: choose))
        try await window.sendShortcut()
        try await waitForCondition { reply.commandDrafts["session"]?.text == "" }
        try await type("Thanks", in: window, host)
        try await waitForCondition { reply.drafts[newest.id] == "Thanks" }
        try await window.sendShortcut()
        try await waitForCondition { receipts.count == 2 }
        XCTAssertEqual(receipts.last, RecordedReply(messageID: newest.id, choice: "Thanks"))
    }

    func testARowsReplyDraftAndAPaddedCommandEachGoOutOnce() async throws {
        let service = SessionCommandService(offered: offered)
        let reply = AttentionReplyState()
        var receipts: [RecordedReply] = []
        let (window, host) = show(composer([message()], reply, service, onChoose: { text, id in
            receipts.append(RecordedReply(messageID: id, choice: text))
            return nil
        }))
        defer { window.close() }
        try await waitForCondition { reply.commandDrafts["session"]?.menu.offered.count == 2 }
        reply.drafts["result"] = "/return"
        try await waitForCondition { self.fields(host).first?.stringValue == "/return" }
        try await window.sendShortcut()
        try await waitForCondition { receipts.count == 1 && self.fields(host).first?.stringValue == "" }
        XCTAssertEqual(receipts, [RecordedReply(messageID: "result", choice: "/return")])
        var sent = await service.sent
        XCTAssertEqual(sent, [], "text typed in a message row is a reply")

        try await type(" /return", in: window, host)
        try await waitForCondition { reply.commandDrafts["session"]?.text == " /return" }
        try await window.sendShortcut()
        try await waitForCondition { self.fields(host).first?.stringValue == "" }
        try await window.sendShortcut(expectHandled: false)
        try await settle(host)
        sent = await service.sent
        XCTAssertEqual(sent, ["/return"])
        XCTAssertEqual(receipts.count, 1)
    }

    func testAReplyDraftWhoseTargetClosedStaysReadOnlyWithCommandsOffered() async throws {
        let question = HistoryMessage(id: "question", body: "Ship?", agentName: "Agent",
            direction: "agent_to_boss", status: "delivered", priority: "normal",
            metadata: MessageMetadata(options: ["Ship"]),
            createdAt: AttentionTestSupport.iso(AttentionTestSupport.now), sessionId: "session")
        let service = SessionCommandService(offered: offered)
        let reply = AttentionReplyState()
        reply.drafts[question.id] = "Investigate first"
        let (window, host) = show(composer([question], reply, service, requiredInputs: [question]))
        defer { window.close() }
        try await waitForCondition { self.fields(host).first?.stringValue == "Investigate first" }
        update(host, composer([question], reply, service))
        try await waitForCondition { self.fields(host).first?.isEnabled == false }
        XCTAssertEqual(fields(host).first?.stringValue, "Investigate first")
        XCTAssertEqual(reply.drafts[question.id], "Investigate first")
    }

    func testOrdinaryTextStillGoesOutAsAReply() async throws {
        let service = SessionCommandService(offered: offered)
        let reply = AttentionReplyState()
        var receipt: RecordedReply?
        let (window, host) = show(composer([message()], reply, service, onChoose: { text, id in
            receipt = RecordedReply(messageID: id, choice: text)
            return nil
        }))
        defer { window.close() }
        try await waitForCondition { reply.commandDrafts["session"]?.menu.offered.count == 2 }
        try await type("/gone now", in: window, host)
        try await settle(host)
        try write(host, name: "session-commands-unknown-light")
        try await window.sendShortcut()
        try await waitForCondition { receipt != nil }
        XCTAssertEqual(receipt, RecordedReply(messageID: "result", choice: "/gone now"))
        try await waitForCondition { reply.commandDrafts["session"]?.text == "" }
        let sent = await service.sent
        XCTAssertEqual(sent, [])
    }

    private func composer(_ history: [HistoryMessage], _ reply: AttentionReplyState,
                          _ service: SessionCommandService,
                          requiredInputs: [HistoryMessage] = [], onSent: @escaping () -> Void = {},
                          onChoose: @escaping (String, MessageID) async -> ReplyFeedback? = { _, _ in
                              XCTFail("A command must not go out as a reply")
                              return nil
                          }) -> some View {
        let context = SessionContext(id: "session", snapshot: OverviewSnapshot(history: history, live: nil,
            now: AttentionTestSupport.now, requiredInputs: requiredInputs, requiredInputLoaded: true), inventory: SessionInventory())
        return VStack(spacing: 0) {
            ScrollView { Text(verbatim: "Conversation").frame(maxWidth: .infinity, minHeight: 600) }
                .background(TodayStyle.ground)
            SessionComposer(context: context, reply: reply, commands: service, onCommandSent: onSent,
                            onChoose: onChoose)
        }
    }

    private func message(_ id: MessageID = "result", at seconds: TimeInterval = 0) -> HistoryMessage {
        HistoryMessage(id: id, body: "Build finished", agentName: "Agent", direction: "agent_to_boss",
            status: "delivered", priority: "normal",
            createdAt: AttentionTestSupport.iso(AttentionTestSupport.now.addingTimeInterval(seconds)),
            sessionId: "session")
    }

    private func show(_ view: some View, scheme: ColorScheme = .light) -> (NSWindow, NSHostingView<AnyView>) {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: AnyView(EmptyView()))
        update(host, view, scheme: scheme)
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 620, height: 360),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        return (window, host)
    }

    /// The same wrapper every time keeps the composer's identity, and so its state.
    private func update(_ host: NSHostingView<AnyView>, _ view: some View, scheme: ColorScheme = .light) {
        host.rootView = AnyView(view.environment(\.colorScheme, scheme))
    }

    private func fields(_ view: NSView) -> [NSTextField] {
        view.subviews.flatMap { child in (child as? NSTextField).map { [$0] } ?? fields(child) }
            .filter(\.isEditable)
    }

    private func scrollViews(_ view: NSView) -> [NSScrollView] {
        view.subviews.flatMap { child in ((child as? NSScrollView).map { [$0] } ?? []) + scrollViews(child) }
    }

    private func type(_ text: String, in window: NSWindow, _ host: NSView) async throws {
        try await waitForCondition { self.fields(host).first?.isEnabled == true }
        XCTAssertTrue(window.makeFirstResponder(try XCTUnwrap(fields(host).first)))
        try await insert(text, in: window)
    }

    private func insert(_ text: String, in window: NSWindow) async throws {
        try await waitForCondition { window.firstResponder is NSTextView }
        let editor = try XCTUnwrap(window.firstResponder as? NSTextView)
        editor.insertText(text, replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
    }

    private func settle(_ host: NSView) async throws {
        try await Task.sleep(for: .milliseconds(250))
        host.layoutSubtreeIfNeeded()
    }

    private func bitmap(_ host: NSView) throws -> NSBitmapImageRep {
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    private func write(_ host: NSView, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_V4_SNAPSHOTS"] else { return }
        let bitmap = try bitmap(host)
        let url = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            .write(to: url.appendingPathComponent("\(name).png"))
    }
}
