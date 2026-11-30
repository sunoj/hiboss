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
        let state = tile.lifecycle.taskState
        // A blocked agent outranks the boss's archive: the panel waits for an answer.
        if !state.isEnded && pendingRequests > 0 { return .now(.needsInput) }
        if preference.placement == .archived { return .archived }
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
