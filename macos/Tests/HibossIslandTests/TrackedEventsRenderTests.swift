// Opt-in render evidence for the Mac Tracked events UI: set HIBOSS_RENDER_DIR to write PNGs of the
// full bot channel window at 900x700 and 1300x800 in light and dark (hidden window; nothing on
// screen) for deploy-bot and billing-bot: the header with the popup's list, the hint chip, the
// Manage sheet, the proposal (sentences), the proposal in edit mode, title parts, and the detail
// with the Turn off confirmation. A popover and a sheet are separate windows AppKit will not draw
// into this one, so the popup list and the sheet are composed over the channel where they appear.
// Synthetic data only. Dependencies: XCTest, AppKit, SwiftUI, HibossKit, the fixtures, SettingsWindowCapture.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class TrackedEventsRenderTests: XCTestCase {
    private typealias Fx = BotChannelFixtures
    private typealias Te = TrackedEventsFixtures

    private struct Bot {
        let name: String
        let billing: Bool
        let messages: [HistoryMessage]
        let charts: [RecordChart]
        let templates: [ChannelTemplate]
        /// The active template the detail and edit renders open.
        let activeID: String
    }

    private static let bots = [
        Bot(name: "deploy-bot", billing: false, messages: Fx.deployBot(),
            charts: [BotChannelChartFixtures.deploys, BotChannelChartFixtures.failedDeploys],
            templates: Te.deployTemplates, activeID: Fx.deploys),
        Bot(name: "billing-bot", billing: true, messages: Fx.billingBot(), charts: [BotChannelChartFixtures.invoices],
            templates: Te.billingTemplates, activeID: Fx.invoices),
    ]

    private static let variants = ["header-popup", "hint", "manage", "proposal", "proposal-edit", "title-parts",
                                   "detail-turn-off"]

    func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the Tracked events UI for review")
        }
        for bot in Self.bots {
            for variant in Self.variants {
                for (width, height) in [(900, 700), (1300, 800)] {
                    for (scheme, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                        let name = "tracked-events-\(bot.name)-\(variant)-\(width)x\(height)-\(scheme)"
                        try await render(bot, variant: variant, size: CGSize(width: width, height: height),
                                         appearance: appearance, directory: directory, name: name)
                    }
                }
            }
        }
    }

    private func render(_ bot: Bot, variant: String, size: CGSize, appearance: NSAppearance.Name,
                        directory: String, name: String) async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "TrackedEventsRenderTests-\(UUID().uuidString)"))
        let model = BotChannelModel(sessionID: Fx.sessionID, notifyService: RenderNotify(), chartLoader: nil,
                                    chart: .loaded(bot.charts), notify: BotNotifyState(level: .alerts, isLoaded: true),
                                    defaults: defaults)
        model.update(messages: bot.messages)
        let templates = ChannelTemplatesStore(sessionID: Fx.sessionID, api: StubTemplateService(bot.templates),
                                              defaults: defaults)
        await templates.load()
        let context = TrackedEventsContext(channel: bot.name, examples: model.timeline.templateExamples,
                                           events: model.chart.eventsByTemplate)
        let channel = BotChannelView(title: bot.name, messages: bot.messages, isLoading: false, now: Fx.now,
                                     model: model, templates: templates)
        let root = composed(channel: channel, overlay: overlay(variant, bot: bot, templates: templates,
                                                               context: context, width: size.width))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: root.frame(width: size.width, height: size.height))
        window.setContentSize(size)
        try await SettingsWindowCapture.write(window, directory: directory, name: name)
        window.close()
    }

    private enum Overlay {
        case none
        case popup(AnyView, trailing: CGFloat)
        case sheet(AnyView)
    }

    private func composed(channel: BotChannelView, overlay: Overlay) -> some View {
        ZStack(alignment: .top) {
            channel
            switch overlay {
            case .none:
                EmptyView()
            case let .popup(view, trailing):
                view.background(TodayStyle.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .padding(.top, 50)
                    .padding(.trailing, trailing)
            case let .sheet(view):
                Color.black.opacity(0.22)
                view.clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 20, y: 8)
            }
        }
    }

    private func overlay(_ variant: String, bot: Bot, templates: ChannelTemplatesStore,
                         context: TrackedEventsContext, width: CGFloat) -> Overlay {
        let navigator = TrackedEventsNavigator(request: TrackedEventsRequest(path: [.template(bot.activeID)])) {}
        let active = templates.template(id: bot.activeID) ?? Te.suggestion(billing: bot.billing)
        switch variant {
        case "header-popup":
            // Under the "Tracked events" button: the header column's trailing inset plus the Notify popup.
            let inset = max(24, (width - 900) / 2 + 24)
            return .popup(AnyView(TrackedEventsPopupList(templates: templates, events: context.events) { _ in }),
                          trailing: inset + 130)
        case "manage":
            return .sheet(AnyView(TrackedEventsSheet(templates: templates, context: context,
                                                     request: TrackedEventsRequest()) {}))
        case "proposal", "proposal-edit":
            return .sheet(AnyView(TemplateProposalView(
                templates: templates, mode: .proposal(Te.suggestion(billing: bot.billing)), context: context,
                navigator: navigator, editing: variant == "proposal-edit").trackedEventsSheetFrame()))
        case "title-parts":
            let template = bot.billing ? active : Te.deploysWithTitleParts
            return .sheet(AnyView(TemplateProposalView(templates: templates, mode: .edit(template), context: context,
                                                       navigator: navigator, showsTitleParts: true)
                .trackedEventsSheetFrame()))
        case "detail-turn-off":
            return .sheet(AnyView(TemplateDetailView(templates: templates, templateID: bot.activeID, context: context,
                                                     navigator: navigator, confirming: .turnOff)
                .trackedEventsSheetFrame()))
        default:
            return .none
        }
    }
}

/// Answers "Alerts only" so the Notify popup renders enabled, as in the app.
private struct RenderNotify: ChannelNotifyServing {
    func channelNotifyLevel(sessionID: String) async throws -> ChannelNotifyLevel { .alerts }
    func setChannelNotifyLevel(_ level: ChannelNotifyLevel, sessionID: String) async throws -> ChannelNotifyLevel { level }
}
