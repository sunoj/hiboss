// A long session opened from the sidebar of the full main window draws its newest messages.
// Exports: SessionThreadAppWindowTests; a window test (the split view and inspector set the
// thread's width), reads pixels without Vision. Run through scripts/window-run.sh.
// Dependencies: AppKit, SwiftUI, HibossKit, MainView and the session anchor fixtures.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SessionThreadAppWindowTests: XCTestCase {
    func testALongSessionOpenedFromTheSidebarDrawsItsNewestMessages() async throws {
        let probe = LayoutProbe()
        let flow = OptionFlowStore()
        let now = Date.now
        let history = SessionAnchorFixtures.history(count: 60, now: now)
            + SessionAnchorFixtures.history(count: 3, now: now, session: "anchor-short")
        let window = try PerfSurveyFixtures.window(MainView(settings: PerfSurveyFixtures.settings(),
            flow: flow, previewHistory: history, panelsModel: try await PerfSurveyFixtures.panels())
            .environment(\.layoutProbe, probe))
        window.appearance = NSAppearance(named: .aqua)
        defer {
            PerfSurveyFixtures.close(window)
            flow.disconnect()
        }
        try await select("anchor-short", in: window, probe: probe)
        XCTAssertGreaterThan(try threadInk(window, probe: probe), 0.01, "Control: a short session draws")
        try await select("anchor-demo", in: window, probe: probe)
        XCTAssertGreaterThan(try threadInk(window, probe: probe), 0.01, "The opened long session is blank")
    }

    private func select(_ session: String, in window: NSWindow, probe: LayoutProbe) async throws {
        try await waitForCondition { probe.anchors["sidebar.session.\(session)"] != nil }
        let anchor = try XCTUnwrap(probe.anchors["sidebar.session.\(session)"])
        let table = try XCTUnwrap(PerfSurveyMetrics.descendants(try XCTUnwrap(window.contentView))
            .compactMap { $0 as? NSTableView }.first { anchor.isDescendant(of: $0) })
        let row = table.row(at: anchor.convert(NSPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: table))
        guard row >= 0 else { return XCTFail("Missing sidebar row for \(session)") }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        try await BoxWindowCaptureSupport.settle(window)
        try await Task.sleep(for: .milliseconds(600))
        try await BoxWindowCaptureSupport.settle(window)
    }

    /// Drawn share of the thread's own area, so the sidebar and inspector cannot pass for it.
    private func threadInk(_ window: NSWindow, probe: LayoutProbe) throws -> Double {
        let host = try XCTUnwrap(window.contentView)
        let thread = try XCTUnwrap(probe.anchors["session.thread"], "No session thread on screen")
        return try SessionAnchorFixtures.inkShare(host, in: thread.convert(thread.bounds, to: host), name: name)
    }
}
