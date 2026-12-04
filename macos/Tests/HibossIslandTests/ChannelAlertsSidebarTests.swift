// Handled alerts on the Mac: the sidebar caption follows the latest unhandled alert (and falls back to the
// loaded messages until the handled state loads), the Alerts count leaves handled alerts out, and an opt-in
// render (HIBOSS_RENDER_DIR, hidden windows) of the sidebar with and without an unhandled alert and of the
// channel with one handled and one unhandled alert, light and dark: BotChannelHeader (Mark all handled),
// BotChannelFilterBar (the Alerts count) and BotChannelList (the Handled control). Synthetic data only.
// Dependencies: XCTest, AppKit, SwiftUI, HibossKit, BotChannelFixtures, SettingsWindowCapture.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class ChannelAlertsSidebarTests: XCTestCase {
    private typealias Fx = BotChannelFixtures
    private let latency = "API latency above 2 s on /v1/sessions for 5 minutes"

    private func store(latest: Bool, handled: Set<MessageID> = []) -> ChannelAlertsStore {
        let entry = ChannelAlertEntry(
            sessionID: Fx.sessionID, handledThrough: latest ? nil : "2026-11-30T15:00:00.000Z", handled: handled,
            unhandled: latest ? 1 : 0,
            latestUnhandled: latest ? ChannelLatestAlert(id: "u4", title: latency, severity: .warning,
                                                         createdAt: "2026-11-30T14:41:00.000Z") : nil)
        return ChannelAlertsStore(api: LocalChannelAlertsService(alerts: [:]), entries: [entry])
    }

    func testTheSidebarCaptionShowsOnlyAnUnhandledAlert() {
        let messages = Fx.alertsOnly()
        XCTAssertEqual(BotChannelRoute.sidebarAlert(sessionID: Fx.sessionID, messages: messages, alerts: nil), latency,
                       "before the handled state loads, the latest loaded alert")
        XCTAssertEqual(BotChannelRoute.sidebarAlert(sessionID: Fx.sessionID, messages: messages,
                                                    alerts: store(latest: true)), latency)
        XCTAssertNil(BotChannelRoute.sidebarAlert(sessionID: Fx.sessionID, messages: messages,
                                                  alerts: store(latest: false)), "every alert is handled")
        XCTAssertEqual(BotChannelRoute.sidebarAlert(sessionID: Fx.sessionID, messages: messages,
                                                    alerts: ChannelAlertsStore()), latency, "not loaded yet")
    }

    func testTheAlertsCountLeavesHandledAlertsOutAndAllKeepsThem() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ChannelAlertsSidebarTests-\(UUID().uuidString)"))
        let model = BotChannelModel(sessionID: Fx.sessionID, notifyService: nil, chartLoader: nil, chart: .loaded([]),
                                    defaults: defaults)
        model.update(messages: Fx.alertsOnly())
        let alerts = store(latest: true, handled: ["u2"])
        let counts = model.timeline.counts { alerts.isHandled($0, sessionID: Fx.sessionID) }
        XCTAssertEqual(counts[.alerts], 1)
        XCTAssertEqual(counts[.all], model.timeline.counts[.all])
        XCTAssertTrue(alerts.hasUnhandled(sessionID: Fx.sessionID, events: model.timeline.events))
        XCTAssertFalse(store(latest: false).hasUnhandled(sessionID: Fx.sessionID, events: model.timeline.events))
    }

    func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render handled alerts for review")
        }
        for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (state, alerts) in [("unhandled", store(latest: true)), ("handled", store(latest: false))] {
                try await capture(sidebar(alerts), size: CGSize(width: 300, height: 520), appearance: appearance,
                                  directory: directory, name: "sidebar-bot-\(state)-\(scheme)")
            }
            try await capture(channel(store(latest: true, handled: ["u2"])), size: CGSize(width: 900, height: 700),
                              appearance: appearance, directory: directory, name: "bot-channel-handled-\(scheme)")
        }
    }

    private func sidebar(_ alerts: ChannelAlertsStore) -> AnyView {
        let snapshot = OverviewSnapshot(history: Fx.alertsOnly(), live: nil, now: Fx.now, requiredInputLoaded: true)
        return AnyView(OverviewSidebar(snapshot: snapshot, selection: .today, historyState: .loaded,
                                       connectionState: .connected, onSelect: { _ in }, onRefresh: {})
            .environment(\.channelAlerts, alerts))
    }

    private func channel(_ alerts: ChannelAlertsStore) throws -> AnyView {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ChannelAlertsSidebarTests-\(UUID().uuidString)"))
        let model = BotChannelModel(sessionID: Fx.sessionID, notifyService: nil, chartLoader: nil, chart: .loaded([]),
                                    notify: BotNotifyState(level: .alerts, isLoaded: true), defaults: defaults)
        model.update(messages: Fx.alertsOnly())
        return AnyView(BotChannelView(title: "uptime-watch", messages: Fx.alertsOnly(), isLoading: false, now: Fx.now,
                                      model: model, templates: ChannelTemplatesStore(sessionID: Fx.sessionID, api: nil,
                                                                                     defaults: defaults))
            .environment(\.channelAlerts, alerts))
    }

    private func capture(_ view: AnyView, size: CGSize, appearance: NSAppearance.Name, directory: String,
                         name: String) async throws {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: view.frame(width: size.width, height: size.height))
        window.setContentSize(size)
        try await SettingsWindowCapture.write(window, directory: directory, name: name)
        window.close()
    }
}
