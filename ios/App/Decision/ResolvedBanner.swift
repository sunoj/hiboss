// Recorded decision outcome, with timeout defaults kept separate from boss choices.
// Exports ResolvedBanner for thread and detail; timestamps are omitted without a receipt.
// Dependencies: DecisionSettlement, SwiftUI semantic type, and design-v4 Theme roles.

import HibossKit
import SwiftUI

struct ResolvedBanner: View {
    let settlement: DecisionSettlement
    var date: Date? = nil
    var optionDescription: String? = nil

    private var neutral: Bool { settlement.isAutoDefault || settlement.dismissed != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label {
                if let reason = settlement.dismissed { Text(verbatim: reason.outcomeTitle) }
                else if settlement.isAutoDefault { Text(verbatim: AnswerAttribution.defaultPicked) }
                else { Text("You chose \(settlement.answer)") }
            } icon: { Image(systemName: settlement.symbol) }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(neutral ? Theme.ink2 : Theme.positive)
            if settlement.isAutoDefault { Text(verbatim: settlement.answer).font(.subheadline) }
            if settlement.dismissed == nil { OptionDescriptionText(text: optionDescription) }
            HStack {
                settlement.attribution
                if let date { RecordedTimeText(date: date) }
            }.font(.caption).foregroundStyle(Theme.ink2)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(neutral ? Theme.surface2 : Theme.settledSoft,
                    in: RoundedRectangle(cornerRadius: 12))
        .accessibilityElement(children: .combine)
    }
}
