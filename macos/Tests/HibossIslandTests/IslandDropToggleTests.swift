// Covers the switch for the notch drop target: off by default, persisted, and honoured live.
// Exports: IslandDropPreferenceTests (logic) and IslandDropToggleWindowTests (hidden panel).
// Dependencies: XCTest, AppKit, HibossKit and the Island drop reveal types.

import AppKit
import HibossKit
import XCTest
@testable import HibossIsland

@MainActor
final class IslandDropPreferenceTests: XCTestCase {
    func testOffByDefaultAndPersisted() throws {
        let suite = "IslandDropPreference.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertFalse(AppSettings(defaults: defaults).islandDrop.isEnabled)
        AppSettings(defaults: defaults).islandDrop.isEnabled = true
        XCTAssertTrue(AppSettings(defaults: defaults).islandDrop.isEnabled)
    }

    func testDismissHidesAShownTargetAndForgetsTheDwell() {
        var policy = IslandDropRevealPolicy()
        policy.send(.presentation(island: true, question: false), at: 0)
        policy.send(.pointer(inHotZone: true), at: 10)
        policy.send(.deadline, at: 11)
        XCTAssertEqual(policy.visibility, .dropTarget)
        policy.send(.dismiss, at: 11.1)
        XCTAssertEqual(policy.visibility, .hidden)
        XCTAssertNil(policy.nextDeadline)
        policy.send(.presentation(island: true, question: true), at: 12)
        policy.send(.dismiss, at: 12.1)
        XCTAssertEqual(policy.visibility, .question, "switching off never hides a question")
    }
}

@MainActor
final class IslandDropToggleWindowTests: XCTestCase {
    func testOffNeverRevealsOnRevealsAndSwitchingOffHidesAtOnce() async throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let point = NSPoint(x: screen.frame.midX, y: screen.frame.maxY - 1)
        let suite = "IslandDropToggle.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        _ = NSApplication.shared
        let settings = AppSettings(defaults: defaults)
        settings.playsSound = false
        let controller = IslandPanelController(flow: OptionFlowStore(), settings: settings,
            pointerLocation: { point })
        defer { controller.panel.close() }
        let reveal = try XCTUnwrap(controller.dropReveal)
        XCTAssertFalse(reveal.isEnabled)
        reveal.pointerMoved(to: point)
        try await Task.sleep(for: .milliseconds(1300))
        XCTAssertFalse(controller.panel.isVisible, "the drop target is off by default")

        settings.islandDrop.isEnabled = true
        reveal.pointerMoved(to: point)
        try await waitForCondition { controller.panel.isVisible }
        settings.islandDrop.isEnabled = false
        XCTAssertFalse(controller.panel.isVisible)
    }
}
