// Preserves panel values while current relay data is outstanding.
// Exports PanelPendingNotice and the shared iOS freshness presentation predicate.
// Dependencies: SwiftUI, HibossKit, Theme and isolated demo freshness fixtures.

import HibossKit
import SwiftUI

extension PanelFreshnessPhrase {
    var isPending: Bool {
        switch self {
        case .waitingForFirstUpdate, .quiet, .asOf: true
        case .updated, .paused, .ended: false
        }
    }
}

@MainActor
func displayedPanelFreshness(_ tile: PanelTile, model: PanelsModel) -> PanelFreshnessPhrase {
    if isDemoMode {
        switch ProcessInfo.processInfo.environment["HIBOSS_DEMO_PANEL_FRESHNESS"] {
        case "awaiting": return .waitingForFirstUpdate(published: nil)
        case "stale": return .quiet(since: .now)
        case "offline": return .asOf(.now)
        default: break
        }
    }
    return model.freshness(for: tile)
}

struct PanelPendingNotice: View {
    let freshness: PanelFreshnessPhrase
    let retry: () async -> Void
    @Environment(\.openConnectionSettings) private var openSettings

    var body: some View {
        CompactRefreshNotice(isRefreshing: freshness.isPending,
                             title: String(localized: "Waiting for panel updates…"),
                             source: .panels, onRetry: retry)
    }
}
