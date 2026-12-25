// Drives the session composer's command list with real key events in native windows.
// Exports: SessionCommandWindowTests; optional light/dark PNG evidence through HIBOSS_V4_SNAPSHOTS.
// Dependencies: XCTest, AppKit, SwiftUI, SessionCommandService and production session components.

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
        press(window, .downArrow)
        press(window, .return)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/ai " }
        try await settle(host)
        try write(host, name: "session-commands-hint-light")
        try await insert("translate this", in: window)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/ai translate this" }
        XCTAssertEqual(reply.drafts.values.filter { !$0.isEmpty }, [], "History must not see the command")
        try await sendShortcut(window)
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
        press(window, .escape)
        try await sendShortcut(window, expectHandled: false)
        press(window, .return)
        try await settle(host)
        XCTAssertEqual(reply.commandDrafts["session"]?.text, "/ret", "a closed list leaves Return alone")
        try await insert("urn", in: window)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/return" }
        try await sendShortcut(window)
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
        click(window, at: NSPoint(x: frame.minX + 40, y: frame.maxY + 50))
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
        for _ in 0..<11 { press(window, .downArrow) }
        try await waitForCondition { list.documentVisibleRect.minY > 50 }
        try await settle(host)
        try write(host, name: "session-commands-long-light")
        let field = try XCTUnwrap(fields(host).first)
        XCTAssertGreaterThanOrEqual(list.convert(list.bounds, to: nil).minY,
                                    field.convert(field.bounds, to: nil).maxY, "the list must not cover the field")
        press(window, .return)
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
        host.rootView = AnyView(composer([old, new], reply, service, onChoose: choose))
        try await settle(host)
        try await sendShortcut(window)
        try await waitForCondition { receipts.count == 1 && reply.commandDrafts["session"]?.text == "" }
        XCTAssertEqual(receipts.last, RecordedReply(messageID: old.id, choice: "/gone"))

        try await type("/return", in: window, host)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "/return" }
        let newest = message("newest", at: 120)
        host.rootView = AnyView(composer([old, new, newest], reply, service, onChoose: choose))
        try await sendShortcut(window)
        try await waitForCondition { reply.commandDrafts["session"]?.text == "" }
        try await type("Thanks", in: window, host)
        try await waitForCondition { reply.drafts[newest.id] == "Thanks" }
        try await sendShortcut(window)
        try await waitForCondition { receipts.count == 2 }
        XCTAssertEqual(receipts.last, RecordedReply(messageID: newest.id, choice: "Thanks"))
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
        host.rootView = AnyView(composer([question], reply, service))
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
        try await sendShortcut(window)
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
        let host = NSHostingView(rootView: AnyView(view.environment(\.colorScheme, scheme)))
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 620, height: 360),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        return (window, host)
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

    private enum Key: UInt16 {
        case `return` = 36, escape = 53, downArrow = 125
        var characters: String {
            switch self {
            case .return: "\r"
            case .escape: "\u{1b}"
            case .downArrow: "\u{F701}"
            }
        }
    }

    private func press(_ window: NSWindow, _ key: Key) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero,
                modifierFlags: key == .downArrow ? [.numericPad, .function] : [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                characters: key.characters, charactersIgnoringModifiers: key.characters, isARepeat: false,
                keyCode: key.rawValue) else { return XCTFail("no key event") }
            window.sendEvent(event)
        }
    }

    private func click(_ window: NSWindow, at point: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1) else { return XCTFail("no mouse event") }
            window.sendEvent(event)
        }
    }

    private func sendShortcut(_ window: NSWindow, expectHandled: Bool = true) async throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        if expectHandled { try await waitForCondition { window.performKeyEquivalent(with: event) } }
        else { _ = window.performKeyEquivalent(with: event) }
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
