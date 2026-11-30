// Opt-in render evidence for a session's own cards: set HIBOSS_RENDER_DIR to write PNGs of the
// full main window on a session at 1440x900 (inspector: cards lead the right column) and 900x760
// (no inspector: the pinned strip), light and dark, for three live + three earlier cards, no
// cards at all, and five cards (paging). Hidden window; nothing on screen. Synthetic data only.
// Covers SessionView, SessionInspector, SessionCardsPlacement and (via the main window) SessionCardSheet's host.
// Dependencies: XCTest, AppKit, SwiftUI, HibossKit, SessionCardsFixtures, SettingsWindowCapture.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SessionCardsRenderTests: XCTestCase {
    private typealias Fx = SessionCardsFixtures

    func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the session cards for review")
        }
        for variant in Fx.Variant.allCases {
            for (width, height) in [(1440, 900), (900, 760)] {
                for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                    let name = "session-cards-\(variant.rawValue)-\(width)x\(height)-\(scheme)"
                    try await render(variant, size: CGSize(width: width, height: height),
                                     appearance: appearance, directory: directory, name: name)
                }
            }
        }
    }

    /// Cards lead the inspector when it is shown, else the strip is pinned above the conversation;
    /// a session without cards has neither (no header, no empty band).
    private func check(_ probe: LayoutProbe, variant: Fx.Variant, wide: Bool) throws {
        let column = probe.anchors["session.cards.column"], strip = probe.anchors["session.cards.strip"]
        guard variant != .none else {
            XCTAssertNil(column, "no cards: nothing in the inspector")
            XCTAssertNil(strip, "no cards: no band")
            return
        }
        if wide {
            XCTAssertNil(strip)
            let cards = try XCTUnwrap(column), title = try XCTUnwrap(probe.anchors["session.inspector.title"])
            let cardsTop = cards.convert(cards.bounds, to: nil).maxY
            let titleTop = title.convert(title.bounds, to: nil).maxY
            XCTAssertGreaterThan(cardsTop, titleTop, "cards are the inspector's first section")
        } else {
            XCTAssertNil(column)
            XCTAssertNotNil(strip)
        }
    }

    private func render(_ variant: Fx.Variant, size: CGSize, appearance: NSAppearance.Name,
                        directory: String, name: String) async throws {
        let probe = LayoutProbe()
        let root = MainView(settings: AppSettings(), flow: OptionFlowStore(),
            initialDestination: .session(Fx.sessionID), previewHistory: Fx.messages(),
            panelsModel: try Fx.panels(variant))
            .environment(\.layoutProbe, probe)
            .frame(width: size.width, height: size.height)
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: root)
        window.setContentSize(size)
        try await SettingsWindowCapture.write(window, directory: directory, name: name)
        // Anchors leave the probe when the window closes, so check while it is open.
        try check(probe, variant: variant, wide: size.width >= 1440)
        window.close()
    }
}
