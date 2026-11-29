// Installs the native, fixed pane selector on the Settings window.
// The hosting view observes window attachment so reopened windows receive the same toolbar.

import AppKit
import SwiftUI

struct SettingsPaneToolbar: NSViewRepresentable {
    @Binding var selection: SettingsPane

    func makeNSView(context: Context) -> PaneToolbarHost {
        PaneToolbarHost()
    }

    func updateNSView(_ view: PaneToolbarHost, context: Context) {
        view.select = { selection = $0 }
        view.pane = selection
        view.updateSelection()
    }
}

final class PaneToolbarHost: NSView, NSToolbarDelegate {
    var select: ((SettingsPane) -> Void)?
    var pane = SettingsPane.connection
    private var titleObservation: NSKeyValueObservation?
    private let paneToolbar = NSToolbar(identifier: "HiBoss.Settings")
    private let identifiers = SettingsPane.allCases.map { NSToolbarItem.Identifier($0.rawValue) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        titleObservation = nil
        guard let window else { return }
        paneToolbar.delegate = self
        paneToolbar.allowsUserCustomization = false
        paneToolbar.displayMode = .iconAndLabel
        window.toolbarStyle = .preference
        window.toolbar = paneToolbar
        // A hosting controller may supply its initial window title after the view attaches.
        titleObservation = window.observe(\.title, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in self?.syncTitle() }
        }
        window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        updateSelection()
    }

    func updateSelection() {
        syncTitle()
        paneToolbar.selectedItemIdentifier = NSToolbarItem.Identifier(pane.rawValue)
    }

    private func syncTitle() {
        guard let window, window.toolbar === paneToolbar, window.title != pane.title else { return }
        window.title = pane.title
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { identifiers }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { identifiers }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { identifiers }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let pane = SettingsPane(rawValue: id.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = pane.title
        item.image = NSImage(systemSymbolName: pane.icon, accessibilityDescription: pane.title)
        item.target = self
        item.action = #selector(choose(_:))
        return item
    }

    @objc private func choose(_ item: NSToolbarItem) {
        if let pane = SettingsPane(rawValue: item.itemIdentifier.rawValue) { select?(pane) }
    }
}
