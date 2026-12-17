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
    var detail: String? = nil
    let retry: () async -> Void

    var body: some View {
        CompactRefreshNotice(isRefreshing: freshness.isPending,
                             title: String(localized: "Waiting for panel updates…"),
                             detail: detail, source: .panels, onRetry: retry)
    }

    /// The age the notice keeps in view while it covers the freshness line; nil when that line
    /// says nothing the notice does not.
    static func detail(for freshness: PanelFreshnessPhrase, at now: Date, lostReason: String?) -> String? {
        switch freshness {
        case .quiet, .asOf: freshness.text(at: now, lostReason: lostReason)
        default: nil
        }
    }
}

/// A panel detail's source and freshness. The waiting notice covers the freshness line in one
/// reserved row, so the card below neither jumps when it appears nor sits under an empty row,
/// and carries the data's age itself so a stale panel still says how stale it is.
struct PanelDetailStatus: View {
    let source: String
    let freshness: PanelFreshnessPhrase
    let lostReason: String?
    let clock: () -> Date
    let retry: () async -> Void
    @Environment(\.surfaceIsVisible) private var isVisible

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: source).font(.callout).foregroundStyle(Theme.ink2)
            ZStack(alignment: .leading) {
                PanelFreshnessLabel(freshness: freshness, lostReason: lostReason, clock: clock).font(.caption)
                    // The waiting notice repeats a stale age; VoiceOver reads it once, there.
                    .accessibilityHidden(PanelPendingNotice.detail(for: freshness, at: clock(),
                                                                   lostReason: lostReason) != nil)
                TimelineView(.periodic(from: .now, by: 1).paused(!isVisible)) { _ in
                    PanelPendingNotice(freshness: freshness,
                                       detail: PanelPendingNotice.detail(for: freshness, at: clock(),
                                                                         lostReason: lostReason),
                                       retry: retry)
                }
            }
        }
    }
}
