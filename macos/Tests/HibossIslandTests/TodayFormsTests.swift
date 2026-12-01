// Verifies which questionnaires reach Today: blocking and unexpired on a visible running panel;
// never an optional one, an expired one, or one on a panel the wall does not show.
// Dependencies: XCTest, HibossKit PanelsModel/PendingQuestionnaire and HibossIsland todayForms.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

final class TodayFormsTests: XCTestCase {
    private func request(_ id: String, panel: String, blocking: Bool, expiresAt: String? = nil) throws -> PendingQuestionnaire {
        let expiry = expiresAt.map { "\"\($0)\"" } ?? "null"
        let json = """
        {"requestId":"\(id)","panelId":"\(panel)","requestRevision":1,"title":"Reviewer contact",
         "blocking":\(blocking),"expiresAt":\(expiry),"createdAt":"2026-11-30T07:10:03Z"}
        """
        return try JSONDecoder().decode(PendingQuestionnaire.self, from: Data(json.utf8))
    }

    func testOnlyBlockingUnexpiredFormsOnVisiblePanelsReachToday() throws {
        let requests = [
            try request("blocking", panel: "warp", blocking: true),
            try request("optional", panel: "warp", blocking: false),
            try request("expired", panel: "warp", blocking: true, expiresAt: "2000-01-01T00:00:00Z"),
            try request("hidden", panel: "archived-or-ended", blocking: true),
        ]
        let forms = TodayForm.select(requests, visible: ["warp": (title: "Warp Pipe iOS beta", source: "ming-claude")],
            now: Date())
        XCTAssertEqual(forms.map(\.id), ["blocking"])
        XCTAssertEqual(forms.first?.panelTitle, "Warp Pipe iOS beta")
    }

    @MainActor func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the section for review")
        }
        let soon = Date().addingTimeInterval(1_800).ISO8601Format()
        let forms = TodayForm.select([try request("a", panel: "warp", blocking: true, expiresAt: soon)],
            visible: ["warp": (title: "Warp Pipe iOS 公开 beta", source: "ming-claude · warppipe/chore/asc-notarize")], now: Date())
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 160),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentViewController = NSHostingController(rootView: TodayFormsSection(forms: forms, now: Date()) { _ in }
                .padding(24).frame(width: 640).background(TodayStyle.ground))
            try await SettingsWindowCapture.write(window, directory: directory, name: "today-forms-\(name)")
            window.close()
        }
    }
}
