// Closes an ask without choosing an option, from any card, without threading it through every view.
// Exports: AskDismissAction, EnvironmentValues.askDismiss (set once by MainView) and DismissAskMenu.
// Dependencies: SwiftUI, HibossKit DismissReason/OptionFlowStore, and AttentionReplyState.

import HibossKit
import SwiftUI

/// `(reason, id)`; nil means the server accepted the dismissal.
struct AskDismissAction {
    let send: @MainActor (DismissReason, MessageID) async -> ReplyFeedback?

    /// Records the dismissal as this card's submission so the card shows progress and errors.
    @MainActor
    func callAsFunction(_ reason: DismissReason, for id: MessageID, reply: AttentionReplyState) async {
        await reply.send(reason.replyBody, for: id) { _, id in await send(reason, id) }
    }
}

extension EnvironmentValues {
    @Entry var askDismiss: AskDismissAction?
}

extension OptionFlowStore {
    /// Dismisses any ask by id and reports that message's own feedback; nil means accepted.
    func dismiss(_ reason: DismissReason, for id: MessageID) async -> ReplyFeedback? {
        if await dismissHistory(id, reason: reason) { return nil }
        return replyFeedback[id] ?? .failed("")
    }
}

/// The secondary control beside an open ask's reply action: never styled like an option.
struct DismissAskMenu: View {
    let messageID: MessageID
    @ObservedObject var reply: AttentionReplyState
    @Environment(\.askDismiss) private var dismiss

    var body: some View {
        Menu {
            ForEach(DismissReason.allCases, id: \.self) { reason in
                Button(reason.label) {
                    Task { await dismiss?(reason, for: messageID, reply: reply) }
                }
                .accessibilityIdentifier("decision.dismiss.\(reason.rawValue)")
            }
        } label: {
            Label(DismissReason.menuTitle, systemImage: "xmark.circle")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .disabled(dismiss == nil || reply.submitting.contains(messageID))
        .accessibilityIdentifier("decision.dismiss.\(messageID.rawValue)")
    }
}
