// Preserves panel values while current relay data is outstanding.
// Exports PanelPendingNotice, PanelDetailStatus and the shared iOS freshness presentation predicate.
// Dependencies: SwiftUI, HibossKit, Theme and isolated demo freshness fixtures.

import HibossKit
import SwiftUI

extension PanelFreshnessPhrase {
    var isPending: Bool {
        switch self {
        case .waitingForFirstUpdate, .quiet, .asOf: true
        case .updated, .paused, .ended, .superseded: false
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

    var body: some View {
        CompactRefreshNotice(isRefreshing: freshness.isPending,
                             title: String(localized: "Waiting for panel updates…"),
                             source: .panels, onRetry: retry)
    }
}

/// A panel detail's source and freshness. The waiting notice covers the freshness line in one
/// reserved row, so the card below neither jumps when it appears nor sits under an empty row.
struct PanelDetailStatus: View {
    let source: String
    let freshness: PanelFreshnessPhrase
    let lostReason: String?
    let clock: () -> Date
    let retry: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: source).font(.callout).foregroundStyle(Theme.ink2)
            ZStack(alignment: .leading) {
                PanelFreshnessLabel(freshness: freshness, lostReason: lostReason, clock: clock).font(.caption)
                PanelPendingNotice(freshness: freshness, retry: retry)
            }
        }
    }
}
