// Exercises the workspace's native titlebar over scrolled session, Today and Box columns.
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
                let band = try await checkBackdrop(window)
                let dir = ProcessInfo.processInfo.environment["HIBOSS_TITLEBAR_SHOTS"]
                if #available(macOS 14.4, *) {
                    let name = (scheme == .light ? "light" : "dark") + "-\(width)"
                    let image = try await capture(window)
                    try verifySeams(image, band: band, scale: window.backingScaleFactor)
                    if let dir { try save(image, directory: dir, name: name) }
                }
            }
        }
    }

    func testScrolledTodayKeepsItsToolbarBackdrop() async throws {
        try await checkWorkspace(.today)
    }

    func testScrolledBoxKeepsItsToolbarBackdrop() async throws {
        try await checkWorkspace(.box)
    }

    private func checkWorkspace(_ destination: OverviewDestination) async throws {
        for scheme in [ColorScheme.light, .dark] {
            let window = try await sessionWindow(scheme, destination: destination)
            defer { window.close() }
            for width in [1320, 820] {
                window.setContentSize(NSSize(width: width, height: 500))
                try await BoxWindowCaptureSupport.settle(window)
                let band = try await checkBackdrop(window, columns: width == 1320 ? 2 : 1)
                XCTAssertGreaterThan(band.width, 200)
                if #available(macOS 14.4, *),
                   let dir = ProcessInfo.processInfo.environment["HIBOSS_TITLEBAR_SHOTS"] {
                    let name = destination == .box ? "box" : "today"
                    let color = scheme == .light ? "light" : "dark"
                    let image = try await capture(window)
                    try save(image, directory: dir, name: "\(name)-\(color)-\(width)")
                }
            }
        }
    }

    private func checkBackdrop(_ window: NSWindow, columns: Int = 1) async throws -> NSRect {
        let content = try XCTUnwrap(window.contentView)
        let views = BoxWindowCaptureSupport.descendants(content)
        let scroll = try XCTUnwrap(views.compactMap { $0 as? NSScrollView }
            .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) })
        let height = try XCTUnwrap(scroll.documentView).frame.height
        XCTAssertGreaterThan(height, scroll.contentSize.height + 100)
        if let table = scroll.documentView as? NSTableView {
            table.scrollRowToVisible(table.numberOfRows / 2)
        } else {
            let target = NSPoint(x: scroll.contentView.bounds.minX, y: (height - scroll.contentSize.height) / 2)
            scroll.contentView.scroll(to: target)
        }
        scroll.reflectScrolledClipView(scroll.contentView)
        try await BoxWindowCaptureSupport.settle(window)
        XCTAssertGreaterThan(scroll.contentView.bounds.minY, 0)

        let effects = views.compactMap { ($0 as? ColumnTitlebarBackdrop.BackdropView)?.frost }
        XCTAssertEqual(effects.count, columns)
        let sorted = effects.sorted { lhs, rhs in
            lhs.convert(lhs.bounds, to: nil).minX < rhs.convert(rhs.bounds, to: nil).minX
        }
        let frost = try XCTUnwrap(sorted.first)
        let band = frost.convert(frost.bounds, to: nil)
        let column = scroll.convert(scroll.bounds, to: nil)
        let pixel = 1 / window.backingScaleFactor
        XCTAssertTrue(window.titlebarAppearsTransparent)
        XCTAssertEqual(frost.blendingMode, .withinWindow)
        XCTAssertGreaterThan(band.height, 20)
        XCTAssertEqual(band.minY, window.contentLayoutRect.maxY, accuracy: pixel)
        XCTAssertEqual(band.maxY, content.convert(content.bounds, to: nil).maxY, accuracy: pixel)
        XCTAssertGreaterThan(band.minX, 0, "The visible sidebar precedes the conversation.")
        XCTAssertEqual(band.maxX, column.maxX, accuracy: pixel)
        if columns == 2 {
            let detail = try XCTUnwrap(sorted.last)
            let next = detail.convert(detail.bounds, to: nil)
            XCTAssertEqual(next.minY, band.minY, accuracy: pixel)
            XCTAssertEqual(next.height, band.height, accuracy: pixel)
            XCTAssertEqual(next.minX, band.maxX, accuracy: 2)
            XCTAssertEqual(next.maxX, content.convert(content.bounds, to: nil).maxX, accuracy: pixel)
        }
        return band
    }

    private func sessionWindow(_ scheme: ColorScheme, destination: OverviewDestination = .session("drawings"))
        async throws -> NSWindow {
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
        let items = (0..<48).map { BoxBrowserFixtures.item("item-\($0)", text: "Reference drawing \($0)") }
        let api = ScriptedBoxBrowser(pages: [BoxPage(items: items)])
        let decisions = destination == .today ? AttentionPreview.populated(now: start).map(\.message) : []
        let history = decisions + messages
        let view = MainView(settings: AppSettings(), flow: OptionFlowStore(),
            initialDestination: destination, previewHistory: history, boxProvider: { api },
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
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        try await waitForCondition { window.toolbar != nil }
        try await BoxWindowCaptureSupport.settle(window)
        return window
    }

    @available(macOS 14.4, *)
    private func capture(_ window: NSWindow) async throws -> CGImage {
        let owned = try await SCShareableContent.currentProcess
        let source = try XCTUnwrap(owned.windows.first { $0.windowID == CGWindowID(window.windowNumber) })
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width * window.backingScaleFactor)
        config.height = Int(window.frame.height * window.backingScaleFactor)
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(
            contentFilter: SCContentFilter(desktopIndependentWindow: source), configuration: config)
    }

    // The scroll view extends beneath the sidebar. Sample the divider that is actually painted
    // just above and below the toolbar, at the column edges found in window coordinates.
    private func verifySeams(_ image: CGImage, band: NSRect, scale: CGFloat) throws {
        let seamY = Int((band.height * scale).rounded())
        for edge in [band.minX, band.maxX] {
            let x = Int((edge * scale).rounded())
            guard x + 4 < image.width else { continue } // No inspector in compact layout.
            let top = try boundaryPixels(image, x: x, y: seamY - 12)
            let body = try boundaryPixels(image, x: x, y: seamY + 12)
            XCTAssertFalse(top.isDisjoint(with: body), "No continuous divider at pixel \(x)")
        }
    }

    private func boundaryPixels(_ image: CGImage, x: Int, y: Int) throws -> Set<Int> {
        let rect = CGRect(x: x - 3, y: y, width: 7, height: 1)
        let bitmap = NSBitmapImageRep(cgImage: try XCTUnwrap(image.cropping(to: rect)))
        let row = try (0..<7).map { try XCTUnwrap(bitmap.colorAt(x: $0, y: 0)?.usingColorSpace(.sRGB)) }
        return Set((1..<7).filter { offset in
            let a = row[offset - 1], b = row[offset]
            return max(abs(a.redComponent - b.redComponent), abs(a.greenComponent - b.greenComponent),
                       abs(a.blueComponent - b.blueComponent)) > 2.0 / 255.0
        })
    }

    private func save(_ image: CGImage, directory: String, name: String) throws {
        let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try data.write(to: URL(fileURLWithPath: directory).appendingPathComponent("session-title-\(name).png"))
    }
}
