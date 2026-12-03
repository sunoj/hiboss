// Exercises the workspace's native titlebar over a long, scrolled conversation.
// Optional captures include only the synthetic test window in light and dark appearances.

import AppKit
import HibossKit
import ScreenCaptureKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class SessionTitlebarTests: XCTestCase {
    func testScrolledSessionKeepsItsNativeTitlebarBackdrop() async throws {
        for scheme in [ColorScheme.light, .dark] {
            let window = try await sessionWindow(scheme)
            defer { window.close() }
            for width in [1320, 900, 1526] {
                window.setContentSize(NSSize(width: width, height: 620))
                try await BoxWindowCaptureSupport.settle(window)
                try await checkBackdrop(window)
                let dir = ProcessInfo.processInfo.environment["HIBOSS_TITLEBAR_SHOTS"]
                if #available(macOS 14.4, *), let dir {
                    let name = (scheme == .light ? "light" : "dark") + "-\(width)"
                    try await capture(window, in: dir, name: name)
                }
            }
        }
    }

    private func checkBackdrop(_ window: NSWindow) async throws {
        let content = try XCTUnwrap(window.contentView)
        let views = BoxWindowCaptureSupport.descendants(content)
        let scroll = try XCTUnwrap(views.compactMap { $0 as? NSScrollView }
            .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) })
        let height = try XCTUnwrap(scroll.documentView).frame.height
        XCTAssertGreaterThan(height, scroll.contentSize.height + 100)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: (height - scroll.contentSize.height) / 2))
        scroll.reflectScrolledClipView(scroll.contentView)
        try await BoxWindowCaptureSupport.settle(window)
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0)

        let effects = views.compactMap { ($0 as? SessionTitlebarBackdrop.BackdropView)?.frost }
        XCTAssertEqual(effects.count, 1)
        let frost = try XCTUnwrap(effects.first)
        let band = frost.convert(frost.bounds, to: nil)
        let column = scroll.convert(scroll.bounds, to: nil)
        let pixel = 1 / window.backingScaleFactor
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertEqual(frost.blendingMode, .withinWindow)
        XCTAssertGreaterThan(band.height, 20)
        XCTAssertEqual(band.minY, window.contentLayoutRect.maxY, accuracy: pixel)
        XCTAssertEqual(band.maxY, content.convert(content.bounds, to: nil).maxY, accuracy: pixel)
        XCTAssertEqual(band.minX, column.minX, accuracy: pixel)
        XCTAssertEqual(band.maxX, column.maxX, accuracy: pixel)
    }

    private func sessionWindow(_ scheme: ColorScheme) async throws -> NSWindow {
        _ = NSApplication.shared
        let start = Date.now
        let messages = (0..<32).map { index in
            HistoryMessage(id: MessageID(rawValue: "titlebar-\(index)"),
                body: "Preview the building elevations and compare the notes for drawing \(index).",
                agentName: index.isMultiple(of: 2) ? "Design" : "Review", direction: "agent_to_boss",
                status: "delivered", priority: "normal",
                createdAt: AttentionTestSupport.iso(start.addingTimeInterval(Double(index - 32))),
                sessionId: "drawings", sessionLabel: "Architecture review")
        }
        let view = MainView(settings: AppSettings(), flow: OptionFlowStore(),
            initialDestination: .session("drawings"), previewHistory: messages,
            panelsModel: PanelsModel(demoMode: true, autoload: false)).environment(\.colorScheme, scheme)
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = []
        let window = NSWindow(contentViewController: controller)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.isReleasedWhenClosed = false
        window.toolbarStyle = .unified
        window.titleVisibility = .visible
        window.appearance = NSAppearance(named: scheme == .light ? .aqua : .darkAqua)
        window.setContentSize(NSSize(width: 1040, height: 620))
        window.center()
        window.makeKeyAndOrderFront(nil)
        try await waitForCondition { window.toolbar != nil }
        try await BoxWindowCaptureSupport.settle(window)
        return window
    }

    @available(macOS 14.4, *)
    private func capture(_ window: NSWindow, in directory: String, name: String) async throws {
        let owned = try await SCShareableContent.currentProcess
        let source = try XCTUnwrap(owned.windows.first { $0.windowID == CGWindowID(window.windowNumber) })
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * window.backingScaleFactor)
        config.height = Int(window.frame.height * window.backingScaleFactor)
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: source), configuration: config)
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("session-title-\(name).png"))
    }
}
