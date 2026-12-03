// The small and medium Home Screen chart faces, with the last server observation.
// A sample chart is used only in the system widget gallery.

import HibossKit
import SwiftUI
import WidgetKit

enum PanelWidgetStatus {
    case choose, connect, unavailable, retry, preview
}

struct PanelChartEntry: TimelineEntry {
    let date: Date
    var panelID: String?
    var reading: PanelWidgetReading?
    var status: PanelWidgetStatus = .choose
}

struct PanelChartWidgetView: View {
    let entry: PanelChartEntry

    private let palette = PanelMiniChartPalette(done: .green, failed: .red, active: .blue,
                                               needsYou: .orange, other: .secondary.opacity(0.45))

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if let reading = entry.reading {
                Text(verbatim: reading.title).font(.headline).lineLimit(2)
                if let value = reading.value {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(verbatim: value).font(.title3.bold().monospacedDigit()).lineLimit(1)
                        if let label = reading.label { Text(verbatim: label).font(.caption).lineLimit(1) }
                    }
                } else if let label = reading.label {
                    Text(verbatim: label).font(.caption).lineLimit(1)
                }
                if let chart = reading.displayChart { draw(chart) }
                Spacer(minLength: 0)
                Text(verbatim: reading.state.title).font(.caption2.weight(.semibold))
                if let date = reading.observed {
                    Text("Observed \(date, format: .dateTime.month().day().hour().minute())").font(.caption2)
                } else if let date = reading.published {
                    Text("Published \(date, format: .dateTime.month().day().hour().minute())").font(.caption2)
                }
            } else if entry.status == .preview {
                Label("Live chart", systemImage: "chart.xyaxis.line").font(.headline)
                Spacer(minLength: 0)
                draw(.series([12, 15, 13, 18, 19, 17, 23], isBar: false))
                Text("Sample").font(.caption).foregroundStyle(.secondary)
            } else {
                Image(systemName: "chart.xyaxis.line").foregroundStyle(.blue)
                Text("Live chart").font(.headline)
                Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .privacySensitive()
    }

    private func draw(_ chart: PanelMiniChart) -> some View {
        PanelMiniChartView(chart: chart, tint: .accentColor, palette: palette)
            .frame(maxWidth: .infinity).padding(.vertical, 2)
    }

    private var message: String {
        switch entry.status {
        case .choose, .preview: "Edit this widget to choose a card."
        case .connect: "Open HiBoss to connect."
        case .unavailable: "This card is unavailable."
        case .retry: "Couldn’t refresh. Tap to open the card."
        }
    }
}
