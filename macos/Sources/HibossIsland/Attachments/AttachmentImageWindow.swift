// A standalone in-app window showing one message image attachment, instead of the browser.
// Exports: AttachmentImageWindow.show(url:title:), one window per attachment URL.
// Dependencies: AppKit, SwiftUI, ImagePreview and AttachmentImageFile.

import AppKit
import SwiftUI

@MainActor
enum AttachmentImageWindow {
    private static var open: [URL: NSWindow] = [:]
    private static var observers: [URL: NSObjectProtocol] = [:]

    /// A plain window works from every surface (main window, Island panel, sheets); a second
    /// click on the same attachment brings its window forward instead of opening another.
    static func show(url: URL, title: String) {
        if let window = open[url] {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 650),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.isReleasedWhenClosed = false
        window.identifier = NSUserInterfaceItemIdentifier("attachment.image.window")
        window.contentViewController = NSHostingController(rootView: ImagePreview(
            title: title, identifier: "attachment",
            source: { reload in try await AttachmentImageFile.local(for: url, reload: reload) },
            close: { [weak window] in window?.close() },
            maxSize: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)))
        window.setContentSize(NSSize(width: 900, height: 650))
        window.center()
        open[url] = window
        observers[url] = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            // Released on the next turn: dropping the last reference inside close() frees the
            // window while AppKit is still closing it.
            Task { @MainActor in
                open[url] = nil
                if let token = observers.removeValue(forKey: url) { NotificationCenter.default.removeObserver(token) }
            }
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    static var openCount: Int { open.count }
}
