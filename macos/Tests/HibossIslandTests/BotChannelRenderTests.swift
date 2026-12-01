// Opt-in render evidence for the Mac bot-channel screen: set HIBOSS_RENDER_DIR to write PNGs of the
// full BotChannelView at 900x700 and 1300x800 in light and dark (hidden window; nothing on screen).
// Variants: deploy-bot with one chart (Deploys), both templates, a count-only template, filtered to
// a template, quiet for 3 days; billing-bot; and a plain alerting bot without templates. Synthetic data only.
// Dependencies: XCTest, AppKit, SwiftUI, HibossKit, BotChannelFixtures, SettingsWindowCapture.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class BotChannelRenderTests: XCTestCase {
    private typealias Fx = BotChannelFixtures
    private typealias Charts = BotChannelChartFixtures

    func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the bot channel for review")
        }
        let variants: [(String, String, [HistoryMessage], RecordChartLoadState)] = [
            ("deploy", "deploy-bot", Fx.deployBot(), .loaded([Charts.deploys])),
            ("both", "deploy-bot", Fx.deployBot(), .loaded([Charts.deploys, Charts.failedDeploys])),
            ("count-only", "deploy-bot", Fx.deployBot(), .loaded([Charts.failedDeploys])),
            ("deploys-filter", "deploy-bot", Fx.deployBot(), .loaded([Charts.deploys, Charts.failedDeploys])),
            ("quiet", "deploy-bot", Fx.deployBot(records: false), .loaded([Charts.quietDeploys])),
            ("billing", "billing-bot", Fx.billingBot(), .loaded([Charts.invoices])),
            ("alerts-only", "uptime-watch", Fx.alertsOnly(), .loaded([])),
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

    private func render(title: String, messages: [HistoryMessage], chart: RecordChartLoadState, size: CGSize,
                        appearance: NSAppearance.Name, directory: String, name: String) async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "BotChannelRenderTests-\(UUID().uuidString)"))
        let model = BotChannelModel(sessionID: Fx.sessionID, notifyService: StubNotify(), chartLoader: nil, chart: chart,
                                    notify: BotNotifyState(level: .alerts, isLoaded: true), defaults: defaults)
        model.update(messages: messages)
        // This variant shows only the Deploys card and rows under its segment.
        if name.contains("deploys-filter") { model.select(.records(templateID: Fx.deploys)) }
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: BotChannelView(
            title: title, messages: messages, isLoading: false, now: Fx.now, model: model,
            templates: ChannelTemplatesStore(sessionID: Fx.sessionID, api: nil, defaults: defaults))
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
