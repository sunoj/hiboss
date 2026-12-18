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
        let (window, _) = try await show(SessionAnchorFixtures.history(count: 2, now: now), now: now)
        defer { window.close() }
        XCTAssertGreaterThan(try inkShare(window), 0.01)
    }

    func testLongSessionOpensOnItsNewestMessages() async throws {
        let now = Date.now
        let (window, _) = try await show(SessionAnchorFixtures.history(count: 60, now: now), now: now)
        defer { window.close() }
        XCTAssertGreaterThan(try inkShare(window), 0.01, "The opened thread shows no messages")
    }

    func testANewMessageKeepsTheNewestMessagesInView() async throws {
        let now = Date.now
        let (window, host) = try await show(SessionAnchorFixtures.history(count: 60, now: now), now: now)
        defer { window.close() }
        for count in 61...63 {
            host.rootView = view(SessionAnchorFixtures.history(count: count, now: now), now: now)
            try await settle(window)
        }
        XCTAssertGreaterThan(try inkShare(window), 0.01, "A new message left the thread blank")
    }

    /// A reader who scrolled up to older messages stays there when new ones arrive.
    func testANewMessageLeavesAReaderWhoScrolledUpInPlace() async throws {
        let now = Date.now
        let (window, host) = try await show(SessionAnchorFixtures.history(count: 60, now: now), now: now)
        defer { window.close() }
        let scroll = try XCTUnwrap(scrollView(in: host))
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        try await settle(window)
        for count in 61...63 {
            host.rootView = view(SessionAnchorFixtures.history(count: count, now: now), now: now)
            try await settle(window)
        }
        XCTAssertEqual(scroll.contentView.bounds.minY, 0, accuracy: 1, "A new message pulled the reader to the end")
    }

    /// After a switch the previous session's end may report leaving the screen late; that must
    /// not stop the new session from following its newest message.
    func testANewMessageAfterASwitchKeepsTheNewestMessagesInView() async throws {
        let now = Date.now
        let (window, host) = try await show(SessionAnchorFixtures.history(count: 60, now: now), now: now)
        defer { window.close() }
        host.rootView = view(SessionAnchorFixtures.history(count: 60, now: now, session: "anchor-other"), now: now,
                             session: "anchor-other")
        try await settle(window)
        for count in 61...63 {
            host.rootView = view(SessionAnchorFixtures.history(count: count, now: now, session: "anchor-other"), now: now,
                                 session: "anchor-other")
            try await settle(window)
        }
        XCTAssertGreaterThan(try inkShare(window), 0.01, "A new message after a switch left the thread blank")
    }

    /// The open decisions load after the thread opened: the one waiting on the boss stays in view
    /// at the top instead of the thread keeping the newest messages it opened on.
    func testADecisionThatLoadsAfterOpeningKeepsTheThreadAtItsTop() async throws {
        let now = Date.now
        let history = SessionAnchorFixtures.history(count: 61, now: now)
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

    private func settle(_ window: NSWindow) async throws {
        for _ in 0..<8 {
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private func inkShare(_ window: NSWindow) throws -> Double {
        try SessionAnchorFixtures.inkShare(XCTUnwrap(window.contentView), name: name)
    }
}
