// The line under the Today deck: how many tickets are behind this one, and questionnaires below.
// Exports: TodayDeckSummary.
// Dependencies: SwiftUI, HibossKit AttentionItem, MessagePriority and CountdownText.

import HibossKit
import SwiftUI

struct TodayDeckSummary: View {
    /// The tickets behind the one on screen, in deck order.
    let others: [AttentionItem]
    let questionnaireCount: Int

    var body: some View {
        if questionnaireCount > 0 {
            let questionnaires = Text(verbatim: questionnaireCount == 1
                ? String(localized: "1 questionnaire below")
                : String(localized: "\(String(questionnaireCount)) questionnaires below"))
                .accessibilityIdentifier("today-ticket-questionnaire-summary")
            if !others.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        swipeSummary.fixedSize()
                        Text(verbatim: "·")
                        questionnaires.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        swipeSummary
                        questionnaires
                    }
                }
                .font(.footnote).foregroundStyle(Theme.ink2)
            } else {
                questionnaires.font(.footnote).foregroundStyle(Theme.ink2)
            }
        } else if !others.isEmpty {
            swipeSummary
        }
    }

    private var swipeSummary: some View {
        HStack(spacing: 5) {
            Text("Swipe for \(String(others.count)) more:")
            ForEach(others.prefix(2)) { item in
                let priority = MessagePriority(raw: item.message.priority)
                if item.id != others.first?.id { Text(verbatim: "·") }
                HStack(spacing: 3) {
                    Text(String(localized: priority.localizedTitle))
                    if let deadline = item.expiresAt {
                        CountdownText(deadline: deadline, bare: true, ticketStyle: true)
                    } else {
                        Text("No deadline")
                    }
                }
            }
            if others.count > 2 { Text(verbatim: "+\(others.count - 2)") }
        }
        .font(.footnote).foregroundStyle(Theme.ink2).lineLimit(1)
        .accessibilityIdentifier("today-ticket-swipe-summary")
    }
}
