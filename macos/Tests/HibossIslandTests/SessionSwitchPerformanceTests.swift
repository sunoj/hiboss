// Measures a sidebar selection into one long group of consecutive agent updates.
// The row probes verify that offscreen Markdown is deferred while the latest update is visible.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SessionSwitchPerformanceTests: XCTestCase {
    func testOpeningMergedUpdatesOnlyLaysOutTheViewport() async throws {
        let probe = LayoutProbe()
        let flow = OptionFlowStore()
        let window = try PerfSurveyFixtures.window(MainView(settings: PerfSurveyFixtures.settings(),
            flow: flow, previewHistory: updates(), panelsModel: try await PerfSurveyFixtures.panels())
            .environment(\.layoutProbe, probe))
        defer {
            PerfSurveyFixtures.close(window)
            flow.disconnect()
        }
        try await waitForCondition { probe.anchors["sidebar.session.build"] != nil }
        try await BoxWindowCaptureSupport.settle(window)
        let anchor = try XCTUnwrap(probe.anchors["sidebar.session.build"])
        let root = try XCTUnwrap(window.contentView)
        let table = try XCTUnwrap(PerfSurveyMetrics.descendants(root).compactMap {
            $0 as? NSTableView
        }.first { anchor.isDescendant(of: $0) })
        let point = anchor.convert(NSPoint(x: anchor.bounds.midX, y: anchor.bounds.midY), to: table)
        let index = table.row(at: point)
        guard index >= 0 else { return XCTFail("Missing session row") }
        let cpu = try await PerfSurveyMetrics.action(window) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        }
        let attached = probe.anchors.keys.filter { $0.hasPrefix("session.entry.") }.count
        print("Session switch: \(attached) attached updates, \(PerfSurveyMetrics.number(cpu)) ms main CPU")
        XCTAssertEqual(table.selectedRow, index)
        let visible = probe.anchors.filter { !$0.value.visibleRect.isEmpty }.keys.sorted()
        let latest = try XCTUnwrap(probe.anchors["session.entry.update-99"])
        XCTAssertFalse(latest.visibleRect.isEmpty, "Visible anchors: \(visible)")
        XCTAssertLessThan(attached, 50, "The entire merged conversation was laid out on selection")
        let scroll = try XCTUnwrap(latest.enclosingScrollView)
        try await captureAppearances(window)
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
        try await waitForCondition {
            probe.anchors["session.entry.update-1"]?.visibleRect.isEmpty == false
        }
    }

    private func captureAppearances(_ window: NSWindow) async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_SNAPSHOT_DIR"] else { return }
        for scheme in [NSAppearance.Name.aqua, .darkAqua] {
            window.appearance = NSAppearance(named: scheme)
            let name = scheme == .aqua ? "session-switch-light" : "session-switch-dark"
            try await SettingsWindowCapture.write(window, directory: directory, name: name)
        }
    }

    private func updates() -> [HistoryMessage] {
        // Keep all updates on the same local day even when the test runs at midnight.
        let start = Calendar.current.startOfDay(for: .now)
        return (0..<100).map { index in
            HistoryMessage(id: MessageID(rawValue: "update-\(index)"),
                body: "**Build update \(index)**\n\nValidation passed for `module-\(index)`.",
                agentName: "Build Agent", direction: "agent_to_boss", status: "delivered",
                priority: "normal", createdAt: ISODate.string(from: start.addingTimeInterval(Double(index))),
                sessionId: "build")
        }
    }
}
