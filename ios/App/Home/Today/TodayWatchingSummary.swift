// Today's short view of live panels: two compact cards and a link to the full wall.
// Exports: TodayWatchingSummary, TodayWatchingTile, TodayWatchingLine and WatchingRoute.
// Dependencies: SwiftUI, HibossKit PanelsModel, PanelDashboardContent, PanelFreshnessLabel.

import HibossKit
import SwiftUI

/// Pushes the full panel wall from Today.
struct WatchingRoute: Hashable { var section: PanelWallSection = .now }

enum TodayWatchingLine {
    /// "label value unit · label value unit" from the panel's first two headline metrics.
    static func text(_ content: PanelDashboardContent, state: PanelValue) -> String? {
        let parts = content.metrics.prefix(2).map { metric in
            let value = [metric.displayValue(in: state), metric.unit].compactMap { $0 }.joined(separator: " ")
            return metric.label + " " + value
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct TodayWatchingSummary: View {
    @ObservedObject var model: PanelsModel
    /// Today shows this many cards; the rest are one tap away.
    static let limit = 2

    var body: some View {
        let tiles = model.nowTiles
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text("Watching").hbSectionHeader()
                Spacer()
                NavigationLink(value: WatchingRoute()) {
                    // The wall it opens shows the filtered panels, so the count matches that.
                    Text("All \(String(tiles.count))").font(.hbSmall)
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
                              freshness: { displayedPanelFreshness(tile, model: model) },
                              clock: { model.serverNow(for: tile.id) }) { model.open(tile.id) }
        }
    }
}

struct TodayWatchingTile: View {
    let tile: PanelTile
    @ObservedObject var store: PanelStore
    let freshness: () -> PanelFreshnessPhrase
    let clock: () -> Date
    let open: () -> Void

    var body: some View {
        let content = PanelDashboardContent(fixture: tile.fixture, state: store.state)
        Button(action: open) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(verbatim: tile.fixture.title).font(.hbSmall.weight(.semibold))
                    .foregroundStyle(Theme.ink).lineLimit(1)
                value(content)
                if let progress = content.progress {
                    ProgressView(value: progress.fraction).tint(tint).accessibilityLabel(Text(verbatim: progress.label))
                } else if let series = content.series {
                    TodaySparkline(values: series.values).stroke(tint, lineWidth: 1.5).frame(height: 14)
                        .accessibilityHidden(true)
                }
                PanelFreshnessLabel(freshness: freshness(), lostReason: tile.lifecycle.lostReason,
                                    clock: clock).font(.caption).foregroundStyle(Theme.ink3)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 114, alignment: .topLeading)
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

    @ViewBuilder private func value(_ content: PanelDashboardContent) -> some View {
        let state = tile.lifecycle.taskState
        if state.requiresAcknowledgement || state == .paused {
            Label { Text(verbatim: state.title) } icon: { Image(systemName: state.symbol) }
                .font(.headline).foregroundStyle(tint)
        } else {
            let metric = content.metrics.first
            let value = metric.map { [$0.displayValue(in: store.state), $0.unit].compactMap { $0 }
                .joined(separator: " ") }
            Text(verbatim: value ?? tile.sourceLabel)
                .font(.headline.monospacedDigit()).foregroundStyle(Theme.ink).lineLimit(2)
        }
    }

}

private struct TodaySparkline: Shape {
    let values: [Double?]

    func path(in rect: CGRect) -> Path {
        let readings = values.compactMap { $0 }.filter(\.isFinite)
        guard let min = readings.min(), let max = readings.max(), values.count > 1 else { return Path() }
        let range = max - min
        var path = Path()
        var continuing = false
        for (index, reading) in values.enumerated() {
            guard let reading, reading.isFinite else { continuing = false; continue }
            let x = rect.width * CGFloat(index) / CGFloat(values.count - 1)
            let fraction = range == 0 ? 0.5 : (reading - min) / range
            let point = CGPoint(x: x, y: rect.height * (1 - fraction))
            if continuing { path.addLine(to: point) } else { path.move(to: point) }
            continuing = true
        }
        return path
    }
}
