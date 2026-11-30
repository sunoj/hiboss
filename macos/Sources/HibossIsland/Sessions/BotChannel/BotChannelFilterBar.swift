// The All · Alerts · Fills · Status segmented filter, each with its event count. A view filter only;
// it never changes notifications. Exports BotChannelFilterBar.
// Dependencies: SwiftUI, HibossKit BotFilter, BotChannelModel.

import HibossKit
import SwiftUI

struct BotChannelFilterBar: View {
    @ObservedObject var model: BotChannelModel

    var body: some View {
        HStack(spacing: 12) {
            Picker(L("Show"), selection: Binding(get: { model.filter }, set: { model.select($0) })) {
                ForEach(model.filters, id: \.self) { filter in
                    Text(verbatim: "\(Self.title(filter)) \(model.timeline.counts[filter].formatted())")
                        .tag(filter)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .accessibilityIdentifier("bot-filter")
            Spacer(minLength: 8)
            Text(L("Newest first · repeats grouped"))
                .font(.caption).foregroundStyle(TodayStyle.tertiary).lineLimit(1)
        }
    }

    static func title(_ filter: BotFilter) -> String {
        switch filter {
        case .all: L("All")
        case .alerts: L("Alerts")
        case .fills: L("Fills")
        case .status: L("Status")
        }
    }
}
