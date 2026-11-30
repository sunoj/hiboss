// The mini chart on a Today Watching card, in the iOS palette, and its row legend.
// Exports: TodayWatchingChart and TodayRowsLegend.
// Dependencies: SwiftUI, HibossKit PanelMiniChartView and PanelRowStatus, Theme.

import HibossKit
import SwiftUI

struct TodayWatchingChart: View {
    let chart: PanelMiniChart
    let tint: Color

    var body: some View {
        PanelMiniChartView(chart: chart, tint: tint, palette: Self.palette)
    }

    static let palette = PanelMiniChartPalette(done: Theme.positive, failed: Theme.negative,
        active: Theme.live, needsYou: Theme.warn, other: Theme.ink4)
}

/// "3/8 done · 1 failed": the row strip's denominator is the table itself.
struct TodayRowsLegend: View {
    let rows: [PanelRowStatus]

    var body: some View {
        let done = rows.filter { $0 == .done }.count
        let failed = rows.filter { $0 == .failed }.count
        HStack(spacing: 4) {
            Text("\(done)/\(rows.count) done").monospacedDigit()
            if failed > 0 {
                Text(verbatim: "·")
                Text("\(failed) failed").monospacedDigit().foregroundStyle(Theme.negative)
            }
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}
