// The Settings window's chrome: a centred pane title over six evenly spaced pane choices (v5.1).
// The system toolbar boxes every item, so six touching boxes read as one crowded strip; the header is
// drawn in the content under a transparent title bar instead, and the window keeps its real title for
// the Window menu and accessibility. The hosting view observes attachment so reopened windows match.
// Exports: SettingsWindowChrome (window setup), SettingsHeader and SettingsPaneBar.

import AppKit
import SwiftUI

struct SettingsWindowChrome: NSViewRepresentable {
    /// 560 pt of pane content under the 88 pt header that the title bar and toolbar used to hold.
    static let size = NSSize(width: 680, height: 648)
    let pane: SettingsPane

    func makeNSView(context: Context) -> SettingsWindowChromeHost { SettingsWindowChromeHost() }

    func updateNSView(_ view: SettingsWindowChromeHost, context: Context) {
        view.pane = pane
        view.syncTitle()
    }
}

final class SettingsWindowChromeHost: NSView {
    var pane = SettingsPane.connection
    private var titleObservation: NSKeyValueObservation?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        titleObservation = nil
        guard let window else { return }
        window.toolbar = nil
        window.styleMask.insert(.fullSizeContentView)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Full-size content folds the title bar into the content, so pin the size once that is set;
        // otherwise a pane laid out before the switch keeps the old title bar height (a 32 pt jump).
        window.setContentSize(SettingsWindowChrome.size)
        // A hosting controller may supply its initial window title after the view attaches.
        titleObservation = window.observe(\.title, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.syncTitle() }
        }
        window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        syncTitle()
    }

    func syncTitle() {
        guard let window, window.title != pane.title else { return }
        window.title = pane.title
    }
}

/// The pane title on the title-bar row, the pane choices under it, and a hairline.
struct SettingsHeader: View {
    @Binding var selection: SettingsPane

    var body: some View {
        VStack(spacing: 0) {
            Text(verbatim: selection.title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 28)
                .accessibilityHidden(true)
            SettingsPaneBar(selection: selection) { selection = $0 }
            Divider()
        }
        .background(.bar)
    }
}

/// The six pane choices, centred under the title.
struct SettingsPaneBar: View {
    let selection: SettingsPane
    let choose: (SettingsPane) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SettingsPane.allCases) { pane in
                SettingsPaneButton(pane: pane, isSelected: pane == selection) { choose(pane) }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
        .padding(.bottom, 8)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings-pane-bar")
    }
}
