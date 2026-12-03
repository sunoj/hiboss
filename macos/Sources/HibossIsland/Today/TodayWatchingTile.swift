// A compact Today card for one running panel: its title and freshness over a value line and a
// mini chart (a row strip, sparkline, bars or progress), as on iOS.
// Exports: TodayWatchingTile and TodayWatchingRowsLegend.
// Dependencies: SwiftUI, HibossKit PanelTile, PanelStore, PanelGlance, PanelMiniChartView, TodayStyle.

import HibossKit
import SwiftUI

struct TodayWatchingTile: View {
    let tile: PanelTile
    @ObservedObject var store: PanelStore
    var timeline: PanelMiniChart? = nil
    let freshness: () -> PanelFreshnessPhrase
    let clock: () -> Date
    let open: () -> Void

    static let palette = PanelMiniChartPalette(done: TodayStyle.settled, failed: .red,
        active: TodayStyle.live, needsYou: TodayStyle.signal, other: TodayStyle.tertiary.opacity(0.35))

    var body: some View {
        let glance = PanelGlance(fixture: tile.fixture, state: store.state)
        Button(action: open) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: tile.fixture.title).font(.callout.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 8)
                    // A failed or paused card says its state once, with its time, in the body.
                    if !Self.showsState(tile.lifecycle.taskState) {
                        PanelFreshnessLabel(freshness: freshness(), lostReason: tile.lifecycle.lostReason,
                                        clock: clock).font(.caption)
                    }
                }
                valueRow(glance).frame(minHeight: 36)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            // Fills the row's height, so two cards side by side end together.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(TodayStyle.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("today.watching.\(tile.id)")
    }

    /// The chart beside the value when the card is wide enough for both, else under it at full
    /// width, so a narrow window never squeezes the value out.
    @ViewBuilder private func valueRow(_ glance: PanelGlance) -> some View {
        if let chart = glance.chart ?? timeline {
            let drawn = PanelMiniChartView(chart: chart, tint: tint, palette: Self.palette)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    summary(glance).frame(minWidth: 140, idealWidth: 140, maxWidth: .infinity, alignment: .leading)
                    drawn.frame(minWidth: 120, idealWidth: 120, maxWidth: 200)
                }
                VStack(alignment: .leading, spacing: 6) {
                    summary(glance)
                    drawn.frame(maxWidth: .infinity)
                }
            }
        } else {
            summary(glance).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// A failed, lost or paused panel says so instead of showing its last value as if it were live.
    static func showsState(_ state: PanelTaskState) -> Bool {
        state.requiresAcknowledgement || state == .paused
    }

    private var tint: Color {
        switch tile.lifecycle.taskState {
        case .failed: .red
        case .lost: .orange
        case .paused: TodayStyle.tertiary
        default: TodayStyle.live
        }
    }

    /// The state when it needs saying, else the headline value and what it counts, then the row
    /// legend or the stage; a panel with none of these names its source.
    @ViewBuilder private func summary(_ glance: PanelGlance) -> some View {
        let state = tile.lifecycle.taskState
        VStack(alignment: .leading, spacing: 2) {
            if Self.showsState(state) {
                PanelFreshnessLabel(freshness: freshness(), lostReason: tile.lifecycle.lostReason, clock: clock)
                    .font(.callout.weight(.semibold)).foregroundStyle(tint)
            } else if let headline = glance.headline {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(verbatim: headline).font(.callout.weight(.semibold).monospacedDigit())
                        .layoutPriority(1)
                    if let label = glance.headlineLabel {
                        Text(verbatim: label).font(.caption).foregroundStyle(TodayStyle.secondary)
                    }
                }
                .lineLimit(1)
            }
            if case let .rows(rows) = glance.chart {
                TodayWatchingRowsLegend(rows: rows)
            } else if let caption = glance.caption ?? (glance.headline == nil ? tile.sourceLabel : nil) {
                Text(verbatim: caption).font(.caption).foregroundStyle(TodayStyle.secondary).lineLimit(1)
            }
        }
    }
}

/// "3/8 done · 1 failed": the row strip's denominator is the table itself.
struct TodayWatchingRowsLegend: View {
    let rows: [PanelRowStatus]

    var body: some View {
        let done = rows.filter { $0 == .done }.count
        let failed = rows.filter { $0 == .failed }.count
        HStack(spacing: 4) {
            Text(L("\(done)/\(rows.count) done")).monospacedDigit()
            if failed > 0 {
                Text(verbatim: "·")
                Text(L("\(failed) failed")).monospacedDigit().foregroundStyle(.red)
            }
        }
        .font(.caption)
        .foregroundStyle(TodayStyle.secondary)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
