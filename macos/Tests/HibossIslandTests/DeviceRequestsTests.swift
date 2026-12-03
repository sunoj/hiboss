// Device Requests on macOS: one notification per new request ID, routing, and sheet rendering.
// Exports: DeviceRequestsTests; set HIBOSS_JOIN_SNAPSHOTS=<dir> to write the rendered sheets.
// Dependencies: XCTest, AppKit, SwiftUI, HibossKit join requests, and the macOS app target.

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class DeviceRequestsTests: XCTestCase {
    func testOneNotificationPerNewRequestID() async {
        let service = PendingJoinService(lists: [[Self.mini], [Self.mini], [Self.mini, Self.lab]])
        let model = JoinRequestsModel { service }
        let center = RecordingJoinCenter()
        let notifier = JoinRequestNotifier(center: center) { true }
        model.onNewRequests = { requests in Task { await notifier.announce(requests) } }

        for _ in 0..<3 {
            await model.refresh()
            await Task.yield()
        }
        model.reset()
        await model.refresh()
        try? await Task.sleep(for: .milliseconds(20))

        XCTAssertEqual(center.notices.map(\.requestID), ["jr-1", "jr-2"])
    }

    func testNoticeMirrorsThePushCopy() {
        let notice = JoinRequestNotice(request: Self.mini)
        XCTAssertEqual(notice.title, L("New device wants to join"))
        XCTAssertEqual(notice.body, "mini (claude, codex) · code 012345")
        XCTAssertEqual(JoinRequestNotice(request: Self.lab).body, "lab · code 999000")
    }

    func testUnauthorizedNotificationsAreNotPosted() async {
        let center = RecordingJoinCenter()
        await JoinRequestNotifier(center: center) { false }.announce([Self.mini])
        XCTAssertTrue(center.notices.isEmpty)
    }

    func testLaterDoesNotAutomaticallyReopenRequest() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let windows = JoinReviewWindows(defaults: defaults)
        let model = JoinRequestsModel { PendingJoinService(lists: [[Self.mini, Self.lab]]) }
        await model.refresh()
        windows.loaded(pending: [])
        _ = NSApplication.shared
        windows.present("jr-1", automatic: true, model: model)
        XCTAssertEqual(windows.count, 1)
        windows.present("jr-2", automatic: true, model: model)
        XCTAssertEqual(windows.count, 2)
        windows.closeAll()
        windows.present("jr-1", automatic: true, model: model)
        XCTAssertEqual(windows.count, 0)
        windows.present("jr-1", automatic: false, model: model)
        XCTAssertEqual(windows.count, 1)
        windows.closeAll()
    }

    func testRemoteDecisionClosesOnlyTheResolvedRequestWindow() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let windows = JoinReviewWindows(defaults: defaults)
        let service = PendingJoinService(lists: [[Self.mini, Self.lab], [Self.lab]])
        let model = JoinRequestsModel { service }
        await model.refresh()
        _ = NSApplication.shared
        defer { windows.closeAll() }
        windows.loaded(pending: [])
        for request in model.requests { windows.present(request.id, automatic: true, model: model) }
        XCTAssertEqual(windows.count, 2)
        await model.refresh()
        windows.loaded(pending: model.requests.map(\.id))
        XCTAssertEqual(windows.count, 1)
        XCTAssertFalse(NSApp.windows.contains { $0.isVisible && $0.title.contains(Self.mini.deviceLabel) })
        XCTAssertTrue(NSApp.windows.contains { $0.isVisible && $0.title.contains(Self.lab.deviceLabel) })
    }

    func testAnAutomaticWindowNeverTakesTheKeyboardAndRequestsAlreadyWaitingDoNotOpen() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let windows = JoinReviewWindows(defaults: defaults)
        let model = JoinRequestsModel { PendingJoinService(lists: [[Self.mini, Self.lab]]) }
        await model.refresh()
        _ = NSApplication.shared
        // The first load for an account sees what is already waiting; nothing pops up.
        windows.loaded(pending: [Self.mini.id])
        windows.present(Self.mini.id, automatic: true, model: model)
        XCTAssertEqual(windows.count, 0)
        // A request that arrives later opens, in front, without the keyboard.
        windows.loaded(pending: [Self.mini.id, Self.lab.id])
        windows.present(Self.lab.id, automatic: true, model: model)
        let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.title.contains("lab") })
        XCTAssertFalse(window.isKeyWindow, "typing in another app must never reach the review window")
        windows.closeAll()
        // A relaunch on the same server keeps what was seen: a request that arrived while
        // HiBoss was closed still opens.
        windows.enterScope("https://one.example")
        windows.loaded(pending: [Self.mini.id])
        windows.enterScope("https://one.example")
        windows.loaded(pending: [Self.mini.id, Self.lab.id])
        windows.present(Self.lab.id, automatic: true, model: model)
        XCTAssertEqual(windows.count, 1)
        // A different server starts unseeded, so its waiting requests do not flood in.
        windows.enterScope("https://two.example")
        windows.loaded(pending: [Self.mini.id, Self.lab.id])
        windows.present(Self.mini.id, automatic: true, model: model)
        XCTAssertEqual(windows.count, 0)
    }

    func testAnExplicitOpenNeverForgetsAnotherRemembered() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let windows = JoinReviewWindows(defaults: defaults)
        let model = JoinRequestsModel { PendingJoinService(lists: [[Self.mini, Self.lab]]) }
        _ = NSApplication.shared
        windows.loaded(pending: [])
        windows.present(Self.mini.id, automatic: true, model: model)
        windows.closeAll()
        windows.present(Self.lab.id, automatic: false, model: model)
        windows.closeAll()
        windows.present(Self.mini.id, automatic: true, model: model)
        XCTAssertEqual(windows.count, 0, "the explicit open of lab must not drop mini from the remembered set")
    }

    func testForegroundReviewWindowInBothAppearances() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_SETTINGS_SHOTS"] else {
            throw XCTSkip("Settings capture directory was not supplied")
        }
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let windows = JoinReviewWindows(defaults: defaults)
        let model = JoinRequestsModel { PendingJoinService(lists: [[Self.mini]]) }
        await model.refresh()
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            windows.present(Self.mini.id, automatic: false, model: model)
            let window = try XCTUnwrap(NSApp.windows.first { $0.isVisible && $0.title.contains(Self.mini.deviceLabel) })
            defer { windows.closeAll() }
            window.appearance = NSAppearance(named: appearance)
            try await SettingsWindowCapture.write(window, directory: directory, name: "review-" + name)
        }
    }

    func testDeviceRequestsAbsentFromHistorySidebar() async throws {
        XCTAssertEqual(OverviewSidebar.historyCategories.map(\.title), [L("All messages"), L("Completed")])
        let sidebar = OverviewSidebar(snapshot: OverviewSnapshot(history: [], live: nil, now: .now),
            selection: .today, historyState: .loaded, connectionState: .connected,
            onSelect: { _ in }, onRefresh: {})
        let host = NSHostingView(rootView: sidebar)
        let window = try await StableWindowSupport.show(host)
        defer { window.close() }
        XCTAssertFalse(StableWindowSupport.descendants(host).contains {
            $0.accessibilityIdentifier() == "overview.deviceRequests"
        })
    }

    func testSheetAndListRenderOffscreen() async throws {
        let model = JoinRequestsModel { PendingJoinService(lists: [[Self.mini, Self.lab]]) }
        await model.refresh()
        let forbidden = JoinRequestsModel {
            PendingJoinService(lists: [], error: JoinRequestError.forbidden)
        }
        await forbidden.refresh()
        let views: [(String, AnyView, NSSize)] = [
            ("sheet", AnyView(JoinRequestSheet(requestID: "jr-1", model: model)), NSSize(width: 480, height: 600)),
            ("sheet-no-code", AnyView(JoinRequestSheet(requestID: "jr-3", model: Self.noCodeModel())),
             NSSize(width: 480, height: 600)),
            ("list", AnyView(Form { DeviceRequestsView(model: model, review: { _ in }) }.formStyle(.grouped)),
             NSSize(width: 760, height: 360)),
            ("forbidden", AnyView(Form { DeviceRequestsView(model: forbidden, review: { _ in }) }.formStyle(.grouped)),
             NSSize(width: 760, height: 360)),
        ]
        for (name, view, size) in views {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let bitmap = try await render(view, size: size, appearance: appearance)
                XCTAssertGreaterThanOrEqual(bitmap.pixelsWide, Int(size.width))
                write(bitmap, name: "\(name)-\(appearance == .aqua ? "light" : "dark")")
            }
        }
    }

    private func render(_ view: AnyView, size: NSSize, appearance: NSAppearance.Name) async throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view)
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size),
            styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.orderFront(nil)
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        return bitmap
    }

    private func write(_ bitmap: NSBitmapImageRep, name: String) {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_JOIN_SNAPSHOTS"],
              let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: directory).appendingPathComponent("join-\(name).png"))
    }

    private static func noCodeModel() -> JoinRequestsModel {
        let request = JoinRequest(id: "jr-3", deviceLabel: "lab", verificationCode: nil)
        return JoinRequestsModel { PendingJoinService(lists: [[request]]) }
    }

    static let mini = JoinRequest(
        id: "jr-1", deviceLabel: "mini", deviceHost: "mini.local", inviterLabel: "Office Mac",
        verificationCode: "012345",
        profiles: [JoinRequestProfile(profile: "claude", name: "mini-claude"),
                   JoinRequestProfile(profile: "codex", name: "mini-codex")],
        createdAt: "2026-10-03 08:00:00"
    )
    static let lab = JoinRequest(id: "jr-2", deviceLabel: "lab", verificationCode: "999000")
}

@MainActor
private final class RecordingJoinCenter: JoinRequestNotifying {
    var notices: [JoinRequestNotice] = []
    func postJoinRequest(_ notice: JoinRequestNotice) async throws { notices.append(notice) }
}

final class PendingJoinService: JoinRequestServing, @unchecked Sendable {
    private var lists: [[JoinRequest]]
    private let error: Error?

    init(lists: [[JoinRequest]], error: Error? = nil) {
        self.lists = lists
        self.error = error
    }

    func listPendingJoinRequests() async throws -> [JoinRequest] {
        if let error { throw error }
        return lists.count > 1 ? lists.removeFirst() : (lists.first ?? [])
    }

    func approveJoinRequest(id: String) async throws -> JoinApproval { throw JoinRequestError.notFound }
    func rejectJoinRequest(id: String) async throws { throw JoinRequestError.notFound }

}
