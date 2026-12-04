// Projects lifecycle and versioned boss preferences into a wall location.
// Both native clients use the group order for their Now surfaces.

public enum PanelWallGroup: Int, Comparable, CaseIterable {
    case needsInput, failed, lost, running, paused, completed, cancelled

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum PanelWallPlace: Equatable { case now(PanelWallGroup), ended, archived }

public enum PanelWall {
    @MainActor public static func place(_ tile: PanelTile, pendingRequests: Int) -> PanelWallPlace {
        let preference = tile.preference
        // Archive hides any card (docs/macos-design-v5.2.md); a blocked agent is still announced
        // through its questionnaire's own push and the menu bar's blocking count.
        if preference.placement == .archived { return .archived }
        // A replaced attempt is history; a pin still keeps it on the wall.
        if tile.isSuperseded && preference.placement != .pinned { return .ended }
        let state = tile.lifecycle.taskState
        if !state.isEnded && pendingRequests > 0 { return .now(.needsInput) }
        if preference.placement != .pinned, state.isEnded, let version = tile.metadata?.metadataVersion {
            let handled = state.requiresAcknowledgement
                ? preference.acknowledgedTerminalVersion : preference.seenTerminalVersion
            if handled == version { return .ended }
        }
        switch state {
        case .running: return .now(.running)
        case .paused: return .now(.paused)
        case .failed: return .now(.failed)
        case .lost: return .now(.lost)
        case .completed: return .now(.completed)
        case .cancelled: return .now(.cancelled)
        }
    }
}
