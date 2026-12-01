// Logic of the Mac Tracked events sheet: the navigator (a sheet opened at Manage returns to the
// list; one opened at a template closes when that screen is left or saved), the channel context
// (recent cards newest first, 24-hour counts per template) feeding the shared draft, and the
// store flows the sheet drives (Not now hides the hint, Turn off then reload, viewer read-only).
// Synthetic data only. Dependencies: XCTest, HibossKit, BotChannelFixtures, TrackedEventsFixtures.

import HibossKit
import XCTest
@testable import HibossIsland

@MainActor
final class TrackedEventsLogicTests: XCTestCase {
    private typealias Fx = BotChannelFixtures
    private typealias Te = TrackedEventsFixtures

    func testSheetOpenedAtManageReturnsToTheList() {
        var closed = 0
        let navigator = TrackedEventsNavigator(request: TrackedEventsRequest()) { closed += 1 }
        XCTAssertFalse(navigator.canGoBack)
        navigator.push(.shapes)
        XCTAssertTrue(navigator.canGoBack)
        navigator.back()
        XCTAssertEqual(navigator.path, [])
        navigator.push(.template(Fx.deploys))
        navigator.push(.edit(Fx.deploys))
        navigator.finish()
        XCTAssertEqual(navigator.path, [])
        XCTAssertEqual(closed, 0)
    }

    func testSheetOpenedAtATemplateClosesWhenLeft() {
        var closed = 0
        let navigator = TrackedEventsNavigator(request: TrackedEventsRequest(path: [.template("tpl-refunds")])) {
            closed += 1
        }
        XCTAssertFalse(navigator.canGoBack, "the first screen has no Back; Not now or Done closes it")
        navigator.push(.edit("tpl-refunds"))
        XCTAssertTrue(navigator.canGoBack)
        navigator.back()
        XCTAssertEqual(navigator.path, [.template("tpl-refunds")])
        XCTAssertEqual(closed, 0)
        navigator.back()
        XCTAssertEqual(closed, 1)
        let saved = TrackedEventsNavigator(request: TrackedEventsRequest(path: [.template("tpl-refunds")])) {
            closed += 1
        }
        saved.finish()
        XCTAssertEqual(closed, 2)
    }

    func testSuggestRequestIsRememberedForManage() {
        let navigator = TrackedEventsNavigator(request: TrackedEventsRequest(suggests: true)) {}
        XCTAssertTrue(navigator.suggestsOnOpen)
        XCTAssertFalse(navigator.startedDeep)
    }

    func testChannelExamplesAreNewestFirstAndFeedThePreview() {
        var timeline = BotChannelTimeline(calendar: Calendar(identifier: .gregorian))
        timeline.update(messages: Fx.deployBot())
        let examples = timeline.templateExamples
        XCTAssertEqual(examples.first?.title, "Deploy started")
        let times = examples.compactMap(\.time)
        XCTAssertEqual(times, times.sorted(by: >))
        let preview = TemplateDraft(spec: Te.deploysSpec, examples: examples).preview()
        XCTAssertEqual(preview.rows.count, 3)
        // Numbers and units are joined by a thin space.
        let plain = { (text: String?) in text?.replacingOccurrences(of: "\u{2009}", with: " ") }
        XCTAssertEqual(plain(preview.total), "131 s")
        XCTAssertEqual(preview.rows.first?.columns.map(\.value), ["api", "#1287", "42 s"])
    }

    func testEventsByTemplateReadsOnlyLoadedCharts() {
        XCTAssertEqual(RecordChartLoadState.loading.eventsByTemplate, [:])
        let loaded = RecordChartLoadState.loaded([BotChannelChartFixtures.deploys, BotChannelChartFixtures.failedDeploys])
        XCTAssertEqual(loaded.eventsByTemplate[Fx.deploys], BotChannelChartFixtures.deploys.events)
        XCTAssertEqual(loaded.eventsByTemplate[Fx.failed], BotChannelChartFixtures.failedDeploys.events)
    }

    func testNotNowHidesTheHintButKeepsTheSuggestion() async throws {
        let store = try makeStore(Te.billingTemplates)
        await store.load()
        XCTAssertEqual(store.waiting.map(\.id), ["tpl-refunds"])
        store.dismissHint(try XCTUnwrap(store.template(id: "tpl-refunds")))
        XCTAssertTrue(store.waiting.isEmpty)
        XCTAssertEqual(store.template(id: "tpl-refunds")?.status, .proposed)
    }

    func testViewerSeesTheListButNoHint() async throws {
        let store = try makeStore(Te.billingTemplates, canConfirm: false)
        await store.load()
        XCTAssertEqual(store.templates.count, 2)
        XCTAssertFalse(store.canConfirm)
        XCTAssertTrue(store.waiting.isEmpty)
    }

    func testTurnOffBumpsTheRevisionTheChartsReloadOn() async throws {
        let store = try makeStore(Te.deployTemplates)
        await store.load()
        let before = store.revision
        let outcome = await store.turnOff(try XCTUnwrap(store.template(id: Fx.deploys)))
        guard case let .saved(saved) = outcome else { return XCTFail("expected saved, got \(outcome)") }
        XCTAssertEqual(saved.status, .disabled)
        XCTAssertEqual(store.revision, before + 1)
        XCTAssertEqual(store.templates.last?.id, "tpl-health", "off templates sort last, in creation order")
    }

    func testChangedActivationShowsTheNewerVersion() async throws {
        let service = StubTemplateService(Te.billingTemplates)
        service.updateError = .changed
        let store = try makeStore(service: service)
        await store.load()
        var newer = Te.billingTemplates
        newer[1] = Te.template("tpl-refunds", "Refunds issued", .proposed, spec: Te.refundsSpec, seen: 4,
                               at: "2026-11-30T14:59:00Z")
        service.templates = newer
        let outcome = await store.activate(try XCTUnwrap(store.template(id: "tpl-refunds")))
        guard case let .changed(shown) = outcome else { return XCTFail("expected changed, got \(outcome)") }
        XCTAssertEqual(shown?.name, "Refunds issued")
    }

    private func makeStore(_ templates: [ChannelTemplate], canConfirm: Bool = true) throws -> ChannelTemplatesStore {
        try makeStore(service: StubTemplateService(templates, canConfirm: canConfirm))
    }

    private func makeStore(service: StubTemplateService) throws -> ChannelTemplatesStore {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "TrackedEventsLogicTests-\(UUID().uuidString)"))
        return ChannelTemplatesStore(sessionID: Fx.sessionID, api: service, defaults: defaults)
    }
}
