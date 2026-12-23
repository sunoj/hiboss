// Rendered geometry regressions for cached Home, lists, panels and fallback retries.
// Exports StableSurfaceRenderTests; hosts the real SwiftUI surfaces on the test simulator.
// Dependencies: XCTest, UIKit, SwiftUI, and the iOS app target.

@testable import HibossKit
import SwiftUI
import UIKit
import XCTest
@testable import HiBoss

@MainActor
final class StableSurfaceRenderTests: XCTestCase {
    func testWorkingCountUsesSecondaryInk() throws {
        let header = TodayHeader(requestCount: 0, working: 1, allClear: true,
                                 firstRun: false, checking: false, showsTitle: true)
        let renderer = ImageRenderer(content: header.environment(\.colorScheme, .light))
        renderer.proposedSize = ProposedViewSize(width: 390, height: nil)
        let image = try XCTUnwrap(renderer.cgImage)
        let pixels = try rgbaPixels(image)
        let blue = stride(from: 0, to: pixels.count, by: 4).filter {
            Int(pixels[$0 + 2]) > Int(pixels[$0]) + 30 && Int(pixels[$0 + 2]) > Int(pixels[$0 + 1]) + 30
        }.count
        XCTAssertEqual(blue, 0, "The working count shares the neutral summary line")
    }

    func testHomeCachedStatusDoesNotMoveAllClear() async {
        let settled = verdict(status: nil)
        let refreshing = verdict(status: "Reconnecting")
        let failed = verdict(status: "Offline")
        let baseline = await height(settled)
        let held = await height(refreshing)
        let error = await height(failed)
        XCTAssertEqual(held, baseline, accuracy: 1)
        XCTAssertEqual(error, baseline, accuracy: 1)
    }

    func testPanelNoticeKeepsItsReservedHeightThroughRecovery() async {
        let settled = await height(PanelPendingNotice(freshness: .updated(.now), retry: {}))
        let pending = await height(PanelPendingNotice(freshness: .waitingForFirstUpdate(published: nil), retry: {}))
        XCTAssertEqual(pending, settled, accuracy: 1)
    }

    func testPanelDetailStatusHoldsNoEmptyRow() async {
        func status(_ freshness: PanelFreshnessPhrase) -> PanelDetailStatus {
            PanelDetailStatus(source: "builder@office-arch · rbox/main", freshness: freshness,
                              lostReason: nil, clock: { .now }, retry: {})
        }
        let settled = await height(status(.updated(.now)))
        let pending = await height(status(.waitingForFirstUpdate(published: nil)))
        let source = await height(Text(verbatim: "builder@office-arch · rbox/main").font(.callout))
        let row = await height(PanelPendingNotice(freshness: .updated(.now), retry: {}))
        // The host measures an empty view taller than zero; compare heights above that baseline.
        let empty = await height(Color.clear.frame(height: 0))
        XCTAssertEqual(pending, settled, accuracy: 1, "The waiting notice does not move the card")
        XCTAssertLessThanOrEqual(settled - empty, (source - empty) + 6 + (row - empty) + 1,
                                 "Freshness shares the notice's reserved row")
    }

    func testWaitingNoticeKeepsTheAgeOfStaleData() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let since = now.addingTimeInterval(-300)
        func detail(_ freshness: PanelFreshnessPhrase) -> String? {
            PanelPendingNotice.detail(for: freshness, at: now, lostReason: nil)
        }
        XCTAssertEqual(detail(.quiet(since: since)), PanelFreshnessPhrase.quiet(since: since).text(at: now))
        XCTAssertEqual(detail(.asOf(since)), PanelFreshnessPhrase.asOf(since).text(at: now))
        XCTAssertNil(detail(.waitingForFirstUpdate(published: nil)), "No age to keep before the first update")
        XCTAssertNil(detail(.updated(since)), "No notice covers fresh data")
    }

    func testStaleWaitingNoticeFitsItsReservedRow() async {
        let row = await height(PanelPendingNotice(freshness: .updated(.now), retry: {}))
        let stale = await height(PanelPendingNotice(freshness: .asOf(.now), detail: "as of 18:20", retry: {}))
        XCTAssertEqual(stale, row, accuracy: 1, "The age line does not grow the reserved row")
    }

    func testQuestionnaireStatusTakesNoRowWhenNoQuestionsAreExpected() async {
        func status(refreshing: Bool, error: String?, reserves: Bool) -> NativeRefreshStatus {
            NativeRefreshStatus(isRefreshing: refreshing, error: error, title: "Loading questions…",
                                reservesRow: reserves, retry: {})
        }
        let idle = await height(status(refreshing: false, error: nil, reserves: false))
        let reloading = await height(status(refreshing: true, error: nil, reserves: false))
        let failed = await height(status(refreshing: false, error: "Offline", reserves: false))
        let expected = await height(status(refreshing: false, error: nil, reserves: true))
        let empty = await height(Color.clear.frame(height: 0))
        XCTAssertEqual(idle, empty, accuracy: 1)
        XCTAssertEqual(reloading, empty, accuracy: 1, "A background reload with no questions stays silent")
        XCTAssertEqual(failed, expected, accuracy: 1, "An error still takes its row")
        XCTAssertGreaterThan(expected - empty, 40)
    }

    func testListRefreshDoesNotShrinkTheContentViewport() async {
        let settled = await viewport(loading: false, error: nil)
        let refreshing = await viewport(loading: true, error: nil)
        let failed = await viewport(loading: false, error: "Offline")
        XCTAssertEqual(refreshing, settled)
        XCTAssertEqual(failed, settled)
    }

    func testTodaySummaryHasOneLineInANarrowWindow() async {
        let loaded = TodayHeader(requestCount: 3, working: 4, allClear: false,
                                 firstRun: false, checking: false, showsTitle: true)
        let checking = TodayHeader(requestCount: 0, working: 4, allClear: false,
                                   firstRun: false, checking: true, showsTitle: true)
        let settled = await height(loaded, width: 220)
        let pending = await height(checking, width: 220)
        XCTAssertEqual(pending, settled, accuracy: 1)
    }

    func testRefreshDoesNotImmediatelyChangeTheHomeStatusLabel() throws {
        let settled = try renderRefreshNotice(isRefreshing: false)
        let refreshing = try renderRefreshNotice(isRefreshing: true)
        let failed = try renderRefreshNotice(isRefreshing: false, error: "Couldn't refresh.")
        XCTAssertEqual(settled, refreshing)
        XCTAssertNotEqual(settled, failed, "The rendered notice must react to a visible status")
    }

    private func renderRefreshNotice(isRefreshing: Bool, error: String? = nil) throws -> Data {
        let notice = CompactRefreshNotice(isRefreshing: isRefreshing, error: error,
                                          title: "Checking messages…", revealsWhenSlow: true)
        let renderer = ImageRenderer(content: notice)
        renderer.proposedSize = ProposedViewSize(width: 390, height: nil)
        return try XCTUnwrap(renderer.uiImage?.pngData())
    }

    func testOpenDetailSurvivesEvictionFromTheBoundedHistory() async throws {
        let store = InboxStore(decisionAlertsEnabled: false)
        let message = HistoryMessage(id: "old", body: "Loaded detail", direction: "agent_to_boss",
                                     status: "delivered", priority: "normal", createdAt: "")
        store.history = [message]
        let window = await window(width: 390)
        window.rootViewController = UIHostingController(rootView: NavigationStack {
            MessageDetailView(store: store, messageID: message.id)
        })
        window.isHidden = false
        defer { window.isHidden = true }
        await settle()
        let before = image(window)
        attach(before, name: "detail-before-eviction")
        store.history = []
        await settle()
        let after = image(window)
        attach(after, name: "detail-after-eviction")
        XCTAssertEqual(before.pngData(), after.pngData(),
                       "Eviction must not return an open detail to loading")
    }

    private func image(_ window: UIWindow) -> UIImage {
        window.layoutIfNeeded()
        return UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    private func attach(_ image: UIImage, name: String) {
        let attachment = XCTAttachment(image: image)
        attachment.name = "en-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testRequiredInputReplacementHasNoRenderedMissingFrame() async {
        let api = ControlledInputAPI()
        let original = HistoryMessage(id: "decision", body: "Original", direction: "agent_to_boss",
                                      status: "delivered", priority: "normal", createdAt: "")
        let replacement = HistoryMessage(id: original.id, body: "Replacement", direction: "agent_to_boss",
                                         status: "delivered", priority: "normal", createdAt: "")
        await api.setResponse([original])
        let store = InboxStore(decisionAlertsEnabled: false)
        store.api = api
        store.requiredInputs = [original]
        store.requiredInputLoaded = true
        store.startRequiredInputs(api)
        defer { store.stop() }
        await api.waitForStream(0)
        let probe = ReplacementFrames()
        let window = await window(width: 390)
        window.rootViewController = UIHostingController(rootView:
            RequiredInputFrameProbe(store: store, frames: probe))
        window.isHidden = false
        defer { window.isHidden = true }
        await settle()
        await api.send(.message(replacement), to: 0)
        await settle()
        XCTAssertEqual(probe.lastBody, "Replacement", "The replacement must reach a rendered frame")
        XCTAssertEqual(probe.missing, 0, "Two same-turn mutations were coalesced in this rendered case")
    }

    func testCheckingAndAllClearFitTheSameCompactRow() throws {
        let settled = try renderedVerdictHeight(checking: false, textSize: .large)
        let checking = try renderedVerdictHeight(checking: true, textSize: .large)
        XCTAssertEqual(settled, 84, accuracy: 1)
        XCTAssertEqual(checking, settled, accuracy: 1)
        let largeChecking = try renderedVerdictHeight(checking: true, textSize: .accessibility3)
        let largeSettled = try renderedVerdictHeight(checking: false, textSize: .accessibility3)
        XCTAssertEqual(largeChecking, largeSettled, accuracy: 1)
    }

    private func renderedVerdictHeight(checking: Bool, textSize: DynamicTypeSize) throws -> CGFloat {
        let renderer = ImageRenderer(content: verdict(status: nil, checking: checking)
            .environment(\.dynamicTypeSize, textSize))
        renderer.proposedSize = ProposedViewSize(width: 390, height: nil)
        return try XCTUnwrap(renderer.uiImage).size.height
    }

    private func verdict(status: String?, checking: Bool = false) -> some View {
        TodayVerdict(allClear: !checking, status: status)
    }

    private func height<V: View>(_ view: V, width: CGFloat = 390) async -> CGFloat {
        let host = UIHostingController(rootView: view)
        let window = await window(width: width)
        window.rootViewController = host
        window.isHidden = false
        await settle()
        let height = host.sizeThatFits(in: CGSize(width: width, height: 10_000)).height
        window.isHidden = true
        return height
    }

    private func viewport(loading: Bool, error: String?) async -> CGRect {
        let recorder = FrameRecorder()
        let view = ListStateView(isLoading: loading, error: error, isEmpty: false,
                                 emptyIcon: "tray", emptyTitle: "Empty", emptyDetail: "No items",
                                 hasLoaded: true, onRetry: {}) {
            Color.clear.overlay {
                GeometryReader { geometry in
                    Color.clear.preference(key: SurfaceFrameKey.self, value: geometry.frame(in: .global))
                }
            }.onPreferenceChange(SurfaceFrameKey.self) { recorder.frame = $0 }
        }
        let host = UIHostingController(rootView: view)
        let window = await window(width: 390)
        window.rootViewController = host
        window.isHidden = false
        await settle()
        window.isHidden = true
        return recorder.frame
    }

    private func window(width: CGFloat) async -> UIWindow {
        let scene = try! await hostWindowScene()
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: width, height: 844)
        return window
    }

    private func settle() async {
        let done = expectation(description: "render delayed refresh feedback")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { done.fulfill() }
        await fulfillment(of: [done], timeout: 2)
    }
}

private final class FrameRecorder: @unchecked Sendable {
    var frame: CGRect = .zero
}

private struct SurfaceFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private final class ReplacementFrames: @unchecked Sendable {
    var missing = 0
    var lastBody: String?
}

private struct RequiredInputFrameProbe: View {
    @ObservedObject var store: InboxStore
    let frames: ReplacementFrames

    var body: some View {
        Group {
            if let message = store.requiredInputs.first {
                Text(verbatim: message.body)
                    .onChange(of: message.body, initial: true) { _, body in frames.lastBody = body }
            } else {
                Text("Absent").onAppear { frames.missing += 1 }
            }
        }
    }
}
