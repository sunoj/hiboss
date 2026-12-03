// Styles the native workspace toolbar over session content and the sidebar divider.
// Exports: ColumnChrome and columnChrome().
// Dependencies: AppKit and SwiftUI.

import AppKit
import SwiftUI

extension View {
    func columnChrome(for destination: OverviewDestination = .today) -> some View {
        let showsBackdrop = if case .session = destination { true } else { false }
        return toolbarBackground(.thickMaterial, for: .windowToolbar)
            .toolbarBackground(showsBackdrop ? .visible : .hidden, for: .windowToolbar)
            .background(ColumnChrome(showsBackdrop: showsBackdrop))
    }
}

struct ColumnChrome: NSViewRepresentable {
    let showsBackdrop: Bool

    func makeNSView(context: Context) -> ColumnChromeView { ColumnChromeView() }

    func updateNSView(_ view: ColumnChromeView, context: Context) {
        view.showsBackdrop = showsBackdrop
        view.schedule()
    }
}

final class ColumnChromeView: NSView {
    var showsBackdrop = false
    private var scheduled = false

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        schedule()
    }

    override func layout() {
        super.layout()
        schedule()
    }

    func schedule() {
        guard !scheduled, window != nil else { return }
        scheduled = true
        Task { @MainActor in
            self.scheduled = false
            self.apply()
        }
    }

    func apply() {
        guard let window else { return }
        if window.titlebarSeparatorStyle != .none {
            window.titlebarSeparatorStyle = .none
        }
        if window.titlebarAppearsTransparent == showsBackdrop {
            window.titlebarAppearsTransparent = !showsBackdrop
        }
        solidLabels(in: window)
    }

    /// A transparent titlebar draws its labels with vibrancy, which washes them out.
    private func solidLabels(in window: NSWindow) {
        guard var root = window.contentView else { return }
        while let parent = root.superview { root = parent }
        let match = window.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
        let name: NSAppearance.Name = match == .darkAqua ? .darkAqua : .aqua
        guard let appearance = NSAppearance(named: name) else { return }
        for child in root.subviews where child.bounds.height > 20 && child.bounds.height < 120 {
            if child.appearance?.name != name { child.appearance = appearance }
        }
    }
}
