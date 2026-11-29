// Today’s panel questionnaire and the decision card used in transcript fallbacks.
// Dependencies: SwiftUI, HibossKit, DecisionTiming and Theme.

import HibossKit
import SwiftUI

struct TodayQuestionnaireRow: View {
    let request: PendingQuestionnaire
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.s) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(verbatim: request.title).font(.hbBodyStrong).foregroundStyle(Theme.ink)
                    (request.blocking ? Text("Questionnaire · Agent waiting") : Text("Questionnaire"))
                        .font(.hbCaption).foregroundStyle(Theme.ink2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.ink3)
                    .accessibilityHidden(true)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(minHeight: ControlMetric.minTap)
            .padding(Space.s)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.large, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("home-questionnaire-\(request.requestId)")
        .accessibilityHint("Opens the panel to answer this questionnaire")
    }

}

// Shared decision content keeps Today and pending thread cards in the same reading order.
struct DecisionCard<Header: View, Choices: View>: View {
    let message: HistoryMessage
    var submitting: String?
    var verifying = false
    var verificationTimedOut = false
    let header: Header
    let choices: Choices
    @Environment(\.openConnectionSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            header
            if let attachment = message.metadata?.attachment {
                MessageAttachmentView(attachment: attachment)
            }
            OptionMediaComparison(options: message.options, media: message.metadata?.optionMedia ?? [],
                                  metadata: message.metadata)
            choices
            DecisionTimingView(timing: DecisionTiming(message: message), messageID: message.id,
                               compact: true, showsNoDeadline: false)
            if verificationTimedOut {
                Text("This is taking longer than expected.").font(.footnote).foregroundStyle(Theme.ink2)
            } else if submitting != nil && !verifying {
                ReplyPendingNote(onSettings: openSettings)
            }
        }
        .hbCard()
    }
}
