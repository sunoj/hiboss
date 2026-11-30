// The Settings header: one window size for every pane, the pane title, and no system toolbar.
// Dependencies: SettingsScene, SettingsWindowChrome, PerfSurveyFixtures and DeviceRequestsTests fixtures.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SettingsHeaderWindowTests: XCTestCase {
    func testEveryPaneKeepsOneWindowSizeItsTitleAndNoSystemToolbar() async throws {
        _ = NSApplication.shared
        let settings = PerfSurveyFixtures.settings()
        let model = JoinRequestsModel { PendingJoinService(lists: [[DeviceRequestsTests.mini]]) }
        await model.refresh()
        let preferences = BossPreferencesStore(api: ChromePreferences())
        var sizes: Set<String> = []
        for pane in SettingsPane.allCases {
            let scene = SettingsScene(settings: settings, flow: OptionFlowStore(), preferencesStore: preferences,
                notifications: MessageNotificationStore(center: ChromeNotificationCenter()),
                joinRequests: model, initialPane: pane)
            let window = NSWindow(contentViewController: NSHostingController(rootView: scene))
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertNil(window.toolbar, "\(pane): the choices are drawn in the header")
            XCTAssertEqual(window.titleVisibility, .hidden, "\(pane): the header shows the title")
            XCTAssertEqual(window.title, pane.title, "\(pane): the Window menu still names the pane")
            sizes.insert("\(Int(window.frame.width))x\(Int(window.frame.height))")
        }
        XCTAssertEqual(sizes.count, 1, "switching panes must not resize the window: \(sizes)")
    }
}

private actor ChromePreferences: BossPreferencesServing {
    func fetchPreferences() async throws -> BossPreferences { BossPreferences() }
    func updatePreferences(_ preferences: BossPreferences) async throws -> BossPreferences { preferences }
}

private final class ChromeNotificationCenter: MessageNotificationCenter {
    var isEnabled = false
    func authorization() async -> MessageNotificationAuthorization { .denied }
    func requestAuthorization() async throws {}
    func post(_ notice: MessageNotice) async throws {}
    func remove(_ messageIDs: [MessageID]) {}
}
