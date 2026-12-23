// Expanded ticket evidence stays in the decision and shares its scroll position.
// These facts show inside the session's own thread, so the session is named, not linked.

import HibossKit
import SwiftUI

struct DecisionTicketDetails: View {
    let message: HistoryMessage
    let isMessageDetail: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let content = message.supplementalContent {
                MediaMarkdownView(content).font(.subheadline).textSelection(.enabled)
            }
            if isMessageDetail {
                MessageDetailsCard(message: message).rows
            } else {
                sessionFacts
            }
        }
        .font(.footnote).foregroundStyle(Theme.ink2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("decision-ticket-details")
    }

    @ViewBuilder private var sessionFacts: some View {
        if let date = message.createdDate {
            LabeledContent("Asked") { RecordedTimeText(date: date) }
        }
        LabeledContent("Agent") { Text(verbatim: message.displayName) }
        if let id = message.sessionId {
            LabeledContent("Session") { Text(verbatim: message.sessionLabel ?? id) }
        }
        ForEach(message.metadata?.files ?? [], id: \.self) { file in
            Text(verbatim: file)
        }
        MessageReactions(message: message)
    }
}
