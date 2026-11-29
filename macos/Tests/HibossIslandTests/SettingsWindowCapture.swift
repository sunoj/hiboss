// Captures a Settings or review window, including its native title bar and toolbar.
// AppKit draws this process's window hierarchy in its current appearance.

import AppKit
import XCTest

@MainActor
enum SettingsWindowCapture {
    static func write(_ window: NSWindow, directory: String, name: String) async throws {
        try await BoxWindowCaptureSupport.settle(window)
        let frame = try XCTUnwrap(window.contentView?.superview)
        let bitmap = try XCTUnwrap(frame.bitmapImageRepForCachingDisplay(in: frame.bounds))
        frame.effectiveAppearance.performAsCurrentDrawingAppearance {
            frame.cacheDisplay(in: frame.bounds, to: bitmap)
        }
        XCTAssertGreaterThanOrEqual(bitmap.pixelsWide, Int(window.frame.width))
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        let folder = URL(fileURLWithPath: directory, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try png.write(to: folder.appendingPathComponent(name + ".png"))
    }
}
