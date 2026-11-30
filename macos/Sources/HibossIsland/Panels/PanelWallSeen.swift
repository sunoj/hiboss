// Records a completed or cancelled outcome after continuous exposure in the key window.
// The task restarts when scrolling, window focus, or the outcome version changes.

import HibossKit
import SwiftUI

struct PanelWallSeen: ViewModifier {
    let tile: PanelTile
    let model: PanelsModel
    let isKey: Bool
    @State private var fullyVisible = false

    private var visibleVersion: Int? {
        guard isKey, fullyVisible, tile.lifecycle.taskState == .completed || tile.lifecycle.taskState == .cancelled,
              let version = tile.metadata?.metadataVersion,
              tile.preference.seenTerminalVersion != version else { return nil }
        return version
    }

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: Bool.self) { geometry in
                guard let viewport = geometry.bounds(of: .scrollView), geometry.size != .zero else { return false }
                return viewport.contains(CGRect(origin: .zero, size: geometry.size))
            } action: { fullyVisible = $0 }
            .task(id: visibleVersion) {
                guard visibleVersion != nil else { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                await model.markSeen(tile)
            }
    }
}
