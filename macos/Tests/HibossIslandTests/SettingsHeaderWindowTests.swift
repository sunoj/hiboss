// The Settings header: one window size for every pane, the pane title, and no system toolbar.
// Dependencies: SettingsScene, SettingsWindowChrome, PerfSurveyFixtures and DeviceRequestsTests fixtures.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SettingsHeaderWindowTests: XCTestCase {
    func testTokenRequestSelectsConnectionAndKeepsSidebarRowsSeparate() async throws {
        _ = NSApplication.shared
        let router = PairingLinkRouter(activate: {})
        let probe = LayoutProbe()
        let oldSelection = UserDefaults.standard.string(forKey: SettingsPane.preferenceKey)
        defer { UserDefaults.standard.set(oldSelection, forKey: SettingsPane.preferenceKey) }
        let scene = SettingsScene(settings: PerfSurveyFixtures.settings(), flow: OptionFlowStore(),
            preferencesStore: BossPreferencesStore(api: ChromePreferences()),
            notifications: MessageNotificationStore(center: ChromeNotificationCenter()),
            pairingLinks: router, initialPane: .about)
        let host = NSHostingController(rootView: scene.environment(\.layoutProbe, probe))
        let window = NSWindow(contentViewController: host)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.makeKeyAndOrderFront(nil)
        window.layoutIfNeeded()
        try await waitForCondition(timeout: .seconds(5)) { window.title == SettingsPane.about.title }
        router.showTokenSettings()
        try await waitForCondition(timeout: .seconds(5)) { window.title == SettingsPane.connection.title }
        try await waitForCondition(timeout: .seconds(5)) {
            probe.anchors[ConnectionSettingsPane.serverFieldID] != nil
        }
        XCTAssertNil(router.tokenRequest)
        XCTAssertNil(window.attachedSheet)
        var frames = [NSRect]()
        for pane in SettingsPane.allCases {
            let anchor = try XCTUnwrap(probe.anchors[SettingsPaneButton.identifier(for: pane)])
            let frame = anchor.convert(anchor.bounds, to: nil)
            XCTAssertGreaterThan(frame.width, 100)
            XCTAssertFalse(frames.contains { $0.intersects(frame) })
            frames.append(frame)
        }
    }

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
            XCTAssertNil(window.toolbar, "\(pane): the choices are drawn in the sidebar")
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
