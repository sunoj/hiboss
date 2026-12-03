// Today's short view of live panels: two compact cards and a link to the full wall.
// Exports: TodayWatchingSummary, TodayWatchingTile and WatchingRoute.
// Dependencies: SwiftUI, HibossKit PanelsModel, PanelGlance, PanelFreshnessLabel, TodayWatchingChart.

import HibossKit
import SwiftUI

/// Pushes the full panel wall from Today.
struct WatchingRoute: Hashable { var section: PanelWallSection = .now }

struct TodayWatchingSummary: View {
    @ObservedObject var model: PanelsModel
    /// Today shows this many cards; the rest are one tap away.
    static let limit = 2

    var body: some View {
        // Lost panels wait in Watching; Today shows only work still in progress.
        let tiles = model.todayTiles
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("Watching").hbSectionHeader()
                Spacer()
                NavigationLink(value: WatchingRoute()) {
                    // The wall it opens shows the filtered panels, so the count matches that.
                    Text("All \(String(model.nowTiles.count))").font(.hbSmall)
                        .frame(minHeight: 45)
                        .contentShape(Rectangle())
                }
                .accessibilityIdentifier("today-watching-all")
            }
            if tiles.isEmpty {
                Text("No panels match the current filter.").font(.hbFootnote).foregroundStyle(Theme.ink2)
                    .padding(.horizontal, Space.m)
            } else {
                HStack(alignment: .top, spacing: 8) { cards(tiles) }
            }
        }
        .padding(.horizontal, Space.m)
        // A container identifier would otherwise replace the identifiers of the cards and the link.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-watching")
    }

    private func cards(_ tiles: [PanelTile]) -> some View {
        ForEach(tiles.prefix(Self.limit)) { tile in
            TodayWatchingTile(tile: tile, store: tile.store,
                              timeline: model.observationTimeline(for: tile),
                              freshness: { displayedPanelFreshness(tile, model: model) },
                              clock: { model.serverNow(for: tile.id) }) { model.open(tile.id) }
        }
    }
}

struct TodayWatchingTile: View {
    let tile: PanelTile
    @ObservedObject var store: PanelStore
    var timeline: PanelMiniChart? = nil
    let freshness: () -> PanelFreshnessPhrase
    let clock: () -> Date
    let open: () -> Void

    var body: some View {
        let glance = PanelGlance(fixture: tile.fixture, state: store.state)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: tile.fixture.title).font(.hbSmall.weight(.semibold))
                    .foregroundStyle(Theme.ink).lineLimit(1)
                value(glance)
                if let chart = glance.chart ?? timeline {
                    TodayWatchingChart(chart: chart, tint: tint)
                    if case let .rows(rows) = chart {
                        TodayRowsLegend(rows: rows).font(.caption).foregroundStyle(Theme.ink2)
                    }
                }
                if glance.chart == nil, let caption = glance.caption ?? (glance.headline == nil ? tile.sourceLabel : nil) {
                    Text(verbatim: caption).font(.caption).foregroundStyle(Theme.ink2).lineLimit(3)
                }
                Spacer(minLength: 0)
                PanelFreshnessLabel(freshness: freshness(), lostReason: tile.lifecycle.lostReason,
                                    clock: clock).font(.caption).foregroundStyle(Theme.ink3)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today-watching-\(tile.id)")
    }

    private var tint: Color {
        switch tile.lifecycle.taskState {
        case .failed: MessagePriority.critical.textColor
        case .lost: .orange
        case .paused: Theme.ink3
        default: Theme.live
        }
    }

    @ViewBuilder private func value(_ glance: PanelGlance) -> some View {
        let state = tile.lifecycle.taskState
        if state.requiresAcknowledgement || state == .paused {
            Label { Text(verbatim: state.title) } icon: { Image(systemName: state.symbol) }
                .font(.headline).foregroundStyle(tint)
        } else if let headline = glance.headline {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(verbatim: headline).font(.headline.monospacedDigit()).foregroundStyle(Theme.ink)
                    .layoutPriority(1)
                if let label = glance.headlineLabel {
                    Text(verbatim: label).font(.caption).foregroundStyle(Theme.ink2)
                }
            }
            .lineLimit(1)
        }
    }
}
