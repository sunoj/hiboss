// Clicks a message image attachment and checks the in-app viewer replaces the browser.
// Verifies one window per attachment, the decoded original inside it, and cleanup on close.
// Dependencies: AppKit, SwiftUI, XCTest and a pre-seeded attachment cache file (no network).

import AppKit
import HibossKit
import SwiftUI
import XCTest
@testable import HibossIsland

@MainActor
final class AttachmentImageWindowTests: XCTestCase {
    func testThumbnailOpensOneInAppViewerAndASecondClickReusesIt() async throws {
        let attachment = try XCTUnwrap(MessageAttachment(urlString: "https://files.example/\(UUID().uuidString).png"))
        let cached = AttachmentImageFile.path(for: attachment.url)
        try FileManager.default.createDirectory(at: AttachmentImageFile.folder, withIntermediateDirectories: true)
        try png(width: 640, height: 400).write(to: cached)
        defer { try? FileManager.default.removeItem(at: cached) }
        let host = NSHostingView(rootView: MessageAttachmentView(attachment: attachment)
            .padding().frame(width: 320, height: 260))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(x: 80, y: 80, width: 320, height: 260),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        host.layoutSubtreeIfNeeded()
        let before = AttachmentImageWindow.openCount

        try click(CGPoint(x: 0.3, y: 0.8), in: host, window: window)
        try await waitForCondition { AttachmentImageWindow.openCount == before + 1 }
        let viewer = try XCTUnwrap(previewWindows().last)
        try await waitForCondition { self.imageView(viewer.contentView)?.image != nil }
        XCTAssertEqual(imageView(viewer.contentView)?.image?.size, NSSize(width: 640, height: 400))

        try click(CGPoint(x: 0.3, y: 0.8), in: host, window: window)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(AttachmentImageWindow.openCount, before + 1)
        XCTAssertEqual(previewWindows().count, before + 1)
        XCTAssertTrue(viewer.isVisible)

        viewer.close()
        try await waitForCondition { AttachmentImageWindow.openCount == before }
    }

    private func previewWindows() -> [NSWindow] {
        NSApp.windows.filter { $0.identifier?.rawValue == "attachment.image.window" && $0.isVisible }
    }

    private func click(_ normalized: CGPoint, in host: NSView, window: NSWindow) throws {
        let point = host.convert(NSPoint(x: normalized.x * host.bounds.width,
            y: (host.isFlipped ? 1 - normalized.y : normalized.y) * host.bounds.height), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 1, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    private func imageView(_ root: NSView?) -> NSImageView? {
        guard let root else { return nil }
        if let image = root as? NSImageView, image.identifier?.rawValue == "attachment.preview.image" {
            return image
        }
        return root.subviews.compactMap { imageView($0) }.first
    }

    private func png(width: Int, height: Int) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.systemTeal.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}
