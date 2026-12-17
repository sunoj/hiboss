// A long session opens on its newest messages, not on an empty stretch below them.
// Exports: SessionThreadAnchorTests; a window test (a lazy stack draws nothing off-window), reads
// pixels without Vision. Run through scripts/window-run.sh.
// Dependencies: AppKit, SwiftUI, HibossKit and the session thread surface.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SessionThreadAnchorTests: XCTestCase {
    /// Control: a session that fits draws ink, so a blank long session is its scroll position.
    func testShortSessionDrawsItsMessages() async throws {
        let now = Date.now
        let (window, _) = try await show(history(count: 2, now: now), now: now)
        defer { window.close() }
        XCTAssertGreaterThan(try inkShare(window), 0.01)
    }

    func testLongSessionOpensOnItsNewestMessages() async throws {
        let now = Date.now
        let (window, _) = try await show(history(count: 60, now: now), now: now)
        defer { window.close() }
        XCTAssertGreaterThan(try inkShare(window), 0.01, "The opened thread shows no messages")
    }

    func testANewMessageKeepsTheNewestMessagesInView() async throws {
        let now = Date.now
        let (window, host) = try await show(history(count: 60, now: now), now: now)
        defer { window.close() }
        for count in 61...63 {
            host.rootView = view(history(count: count, now: now), now: now)
            try await settle(window)
        }
        XCTAssertGreaterThan(try inkShare(window), 0.01, "A new message left the thread blank")
    }

    /// After a switch the previous session's end may report leaving the screen late; that must
    /// not stop the new session from following its newest message.
    func testANewMessageAfterASwitchKeepsTheNewestMessagesInView() async throws {
        let now = Date.now
        let (window, host) = try await show(history(count: 60, now: now), now: now)
        defer { window.close() }
        host.rootView = view(history(count: 60, now: now, session: "anchor-other"), now: now,
                             session: "anchor-other")
        try await settle(window)
        for count in 61...63 {
            host.rootView = view(history(count: count, now: now, session: "anchor-other"), now: now,
                                 session: "anchor-other")
            try await settle(window)
        }
        XCTAssertGreaterThan(try inkShare(window), 0.01, "A new message after a switch left the thread blank")
    }

    /// The open decisions load after the thread opened: the one waiting on the boss stays in view
    /// at the top instead of the thread keeping the newest messages it opened on.
    func testADecisionThatLoadsAfterOpeningKeepsTheThreadAtItsTop() async throws {
        let now = Date.now
        let history = history(count: 61, now: now)
        let ask = try XCTUnwrap(history.last)
        let (window, host) = try await show(history, now: now, loaded: false)
        defer { window.close() }
        host.rootView = view(history, now: now, requiredInputs: [ask])
        try await settle(window)
        let scroll = try XCTUnwrap(scrollView(in: host))
        XCTAssertEqual(scroll.contentView.bounds.minY, 0, accuracy: 1,
                       "The decision waiting on the boss was scrolled out of view")
    }

    private func scrollView(in view: NSView) -> NSScrollView? {
        (view as? NSScrollView) ?? view.subviews.lazy.compactMap(scrollView).first
    }

    private func show(_ history: [HistoryMessage], now: Date, loaded: Bool = true) async throws
        -> (NSWindow, NSHostingView<AnyView>) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.regular)
        let host = NSHostingView(rootView: view(history, now: now, loaded: loaded))
        host.sizingOptions = []
        let screen = try XCTUnwrap(NSScreen.main).visibleFrame
        let window = NSWindow(contentRect: NSRect(x: screen.minX + 20, y: screen.maxY - 640,
            width: 610, height: 608), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        window.appearance = NSAppearance(named: .aqua)
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        try await settle(window)
        return (window, host)
    }

    private func view(_ history: [HistoryMessage], now: Date, session: String = "anchor-demo",
                      requiredInputs: [HistoryMessage] = [], loaded: Bool = true) -> AnyView {
        let snapshot = OverviewSnapshot(history: history, live: nil, now: now,
            requiredInputs: requiredInputs, requiredInputLoaded: loaded)
        return AnyView(SessionThreadView(
            context: SessionContext(id: session, snapshot: snapshot, inventory: SessionInventory()),
            flow: OptionFlowStore(), reply: AttentionReplyState(), connection: .connected,
            onChoose: { _, _ in nil })
            .background(Color.white)
            .environment(\.colorScheme, .light))
    }

    /// A long agent session shaped like a real one: short titles over long Markdown reports, asks
    /// with options and the boss's replies. Oldest first; the lazy stack must estimate unseen rows.
    private func history(count: Int, now: Date, session: String = "anchor-demo") -> [HistoryMessage] {
        (0..<count).flatMap { index -> [HistoryMessage] in
            let created = now.addingTimeInterval(Double(index - count) * 120)
            let asks = index % 3 == 0
            let report = message("\(session)-\(index)", session, "第 \(index) 次进展：服务端、CLI 与发布状态", created,
                metadata: metadata(content: markdown(index), options: asks ? ["批准全部三项", "暂不上线"] : []))
            guard asks, index < count - 1 else { return [report] }
            let reply = message("\(session)-\(index)-reply", session, "批准全部三项", created.addingTimeInterval(40),
                boss: true, replyTo: "\(session)-\(index)")
            return [report, reply]
        }
    }

    private func message(_ id: String, _ session: String, _ body: String, _ created: Date, boss: Bool = false,
                         replyTo: String? = nil, metadata: MessageMetadata? = nil) -> HistoryMessage {
        HistoryMessage(id: MessageID(rawValue: id), body: body, agentName: "Build Agent",
            direction: boss ? "boss_to_agent" : "agent_to_boss", status: replyTo == nil ? "delivered" : "replied",
            priority: "normal", replyTo: replyTo, metadata: metadata, expiresAt: nil,
            createdAt: AttentionTestSupport.iso(created), sessionId: session, sessionLabel: "hiboss/main")
    }

    private func metadata(content: String, options: [String]) -> MessageMetadata? {
        let json: [String: Any] = ["content": content, "options": options]
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return try? JSONDecoder().decode(MessageMetadata.self, from: data)
    }

    private func markdown(_ index: Int) -> String {
        var parts = ["v3 校验器已完成并通过测试，按服务端、CLI、发布端的顺序上线。",
                     "**验证**\n- 服务端全量 1686 个测试通过\n- CLI 全量 636 个测试通过\n- panel-runtime 84 个通过"]
        for step in 0..<(1 + index % 4) {
            parts.append("**\(step + 1). 部署步骤**\n1. 目标：接受新版本的卡片。\n2. 改动：从本地 main 执行部署，"
                + "没有待执行的数据库迁移。\n3. 风险：所有发布都经过这个校验器。\n4. 回滚：退回上一个版本。")
        }
        if index % 2 == 0 { parts.append("```copy 推送命令\nbash ~/release/push.sh\n```") }
        if index % 5 == 0 { parts.append("| 项目 | 结果 |\n|---|---|\n| 服务端 | 通过 |\n| CLI | 通过 |\n| 发布端 | 待定 |") }
        return parts.joined(separator: "\n\n")
    }

    private func settle(_ window: NSWindow) async throws {
        for _ in 0..<8 {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    /// Share of pixels that differ clearly from the white ground: text, dividers, cards.
    private func inkShare(_ window: NSWindow) throws -> Double {
        let host = try XCTUnwrap(window.contentView)
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        if let directory = ProcessInfo.processInfo.environment["HIBOSS_SNAPSHOT_DIR"] {
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name)-anchor.png"))
        }
        var ink = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                if color.brightnessComponent < 0.85 { ink += 1 }
            }
        }
        return Double(ink) / Double((bitmap.pixelsHigh / 2) * (bitmap.pixelsWide / 2))
    }
}
