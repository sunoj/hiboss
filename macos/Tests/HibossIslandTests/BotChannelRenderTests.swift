// Opt-in render evidence for the Mac bot-channel screen: set HIBOSS_RENDER_DIR to write PNGs of the
// full BotChannelView at 900x700 and 1300x800 in light and dark (hidden window; nothing on screen).
// Variants: the trading bot with chart data, the same bot quiet for 3 days, and a plain alerting
// bot that has never had a fill. Synthetic data only.
// Dependencies: XCTest, AppKit, SwiftUI, HibossKit, BotChannelFixtures, SettingsWindowCapture.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class BotChannelRenderTests: XCTestCase {
    private typealias Fx = BotChannelFixtures

    func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the bot channel for review")
        }
        let variants: [(String, String, [HistoryMessage], FillChartLoadState)] = [
            ("chart", "px-filler", Fx.trading(), .loaded(Fx.chart(fills: true))),
            ("fills-filter", "px-filler", Fx.trading(), .loaded(Fx.chart(fills: true))),
            ("chart-empty", "px-filler", Fx.trading(fills: false), .loaded(Fx.chart(fills: false))),
            ("alerts-only", "uptime-watch", Fx.alertsOnly(), .loaded(Fx.neverFilled)),
        ]
        for (variant, title, messages, chart) in variants {
            for (width, height) in [(900, 700), (1300, 800)] {
                for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                    let name = "bot-channel-\(variant)-\(width)x\(height)-\(scheme)"
                    try await render(title: title, messages: messages, chart: chart, size: CGSize(width: width, height: height),
                                     appearance: appearance, directory: directory, name: name)
                }
            }
        }
    }

    private func render(title: String, messages: [HistoryMessage], chart: FillChartLoadState, size: CGSize,
                        appearance: NSAppearance.Name, directory: String, name: String) async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BotChannelRenderTests-\(UUID().uuidString)"))
        let model = BotChannelModel(sessionID: Fx.sessionID, notifyService: StubNotify(), chartLoader: nil, chart: chart,
                                    notify: BotNotifyState(level: .alerts, isLoaded: true), defaults: defaults)
        model.update(messages: messages)
        // Like the mockup, the BSC "started" row is open to show every field.
        model.setExpanded(MessageID(rawValue: "s-bsc"), true)
        // The fills run sits below the fold; this variant shows it under the Fills segment.
        if name.contains("fills-filter") { model.select(.fills) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: BotChannelView(
            title: title, messages: messages, isLoading: false, now: Fx.now, model: model)
            .frame(width: size.width, height: size.height))
        window.setContentSize(size)
        try await SettingsWindowCapture.write(window, directory: directory, name: name)
        window.close()
    }
}

/// Answers "Alerts only" so the Notify popup renders enabled, as in the app.
private struct StubNotify: ChannelNotifyServing {
    func channelNotifyLevel(sessionID: String) async throws -> ChannelNotifyLevel { .alerts }
    func setChannelNotifyLevel(_ level: ChannelNotifyLevel, sessionID: String) async throws -> ChannelNotifyLevel { level }
}
