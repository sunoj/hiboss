// Fixed Settings window with a persistent sidebar and a native title for the Window menu.
// The hosting view observes window attachment so reopened windows match.

import AppKit
import SwiftUI

struct SettingsWindowChrome: NSViewRepresentable {
    static let size = NSSize(width: 836, height: 648)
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

struct SettingsSidebar: View {
    @Binding var selection: SettingsPane
    let pending: Int
    let host: String?
    let status: SettingsConnectionStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(L("Settings"))
                .font(.title2.bold())
                .padding(.leading, 10)
                .padding(.bottom, 12)
            ForEach(SettingsPane.allCases) { pane in
                if pane == .advanced { Divider().padding(8) }
                SettingsPaneButton(pane: pane, isSelected: selection == pane, pending: pending) {
                    selection = pane
                }
            }
            Spacer()
            Divider()
            VStack(alignment: .leading, spacing: 5) {
                if let host {
                    Text(verbatim: host)
                        .lineLimit(2)
                        .truncationMode(.middle)
                        .help(Text(verbatim: host))
                }
                SettingsFooterStatus(text: status.title, isActive: status.isLive)
            }
            .padding(10)
        }
        .padding(.horizontal, 12)
        .padding(.top, 44)
        .padding(.bottom, 10)
        .frame(width: 204)
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("settings-pane-bar")
    }
}
