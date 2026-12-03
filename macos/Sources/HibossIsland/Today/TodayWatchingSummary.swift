// Today's short view of live panels: the first ones still in progress (never lost) and a link to Watching.
// Exports: TodayWatchingSummary.
// Dependencies: SwiftUI, HibossKit PanelsModel, TodayWatchingTile, WatchingRoute.

import HibossKit
import SwiftUI

struct TodayWatchingSummary: View {
    @ObservedObject var panels: PanelsModel
    let onShowAll: () -> Void

    var body: some View {
        let running = panels.todayTiles
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Watching")).font(.headline)
                Text(L("\(running.count) on the wall · \(panels.needsLookCount) need a look"))
                    .foregroundStyle(TodayStyle.secondary).monospacedDigit()
                Spacer()
                Button(L("Show all"), action: onShowAll)
                    .buttonStyle(.link)
                    .accessibilityIdentifier("today.watching.showAll")
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(running.prefix(WatchingRoute.todayLimit)) { tile in
                    TodayWatchingTile(tile: tile, store: tile.store,
                        timeline: panels.observationTimeline(for: tile),
                        freshness: { panels.freshness(for: tile) },
                        clock: { panels.serverNow(for: tile.id) }) { panels.open(tile.id) }
                }
            }
            // The row takes its tallest card's height and every card fills it.
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("today.watching")
    }
}
