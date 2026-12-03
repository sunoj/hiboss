// Keeps the titlebar material inside the conversation column's own view hierarchy.
// AppKit supplies the native toolbar height, including changes in fullscreen.

import AppKit
import SwiftUI

struct SessionTitlebarBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> BackdropView { BackdropView() }
    func updateNSView(_ view: BackdropView, context: Context) { view.needsLayout = true }

    final class BackdropView: NSView {
        let frost = NSVisualEffectView()

        override init(frame: NSRect) {
            super.init(frame: frame)
            clipsToBounds = false
            frost.material = .headerView
            frost.blendingMode = .withinWindow
            frost.identifier = .init("session.titlebar.backdrop")
            addSubview(frost)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func accessibilityIsIgnored() -> Bool { true }

        override func layout() {
            super.layout()
            guard let window, let content = window.contentView else { return }
            let top = content.convert(content.bounds, to: nil).maxY
            let bottom = window.contentLayoutRect.maxY
            let band = convert(NSRect(x: 0, y: bottom, width: 0, height: max(0, top - bottom)), from: nil)
            frost.frame = NSRect(x: bounds.minX, y: band.minY, width: bounds.width, height: band.height)
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            needsLayout = true
        }
    }
}
