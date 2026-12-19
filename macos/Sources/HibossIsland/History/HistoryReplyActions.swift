// A focused reply composer with shared drafts and retry state.
// Exports: HistoryReplyActions; errors stay inside the message stream.
// Dependencies: SwiftUI, HibossKit, AttentionReplyState, and DismissAskMenu for open asks.

import HibossKit
import SwiftUI

struct HistoryReplyActions: View {
    let message: HistoryMessage
    @ObservedObject var reply: AttentionReplyState
    let answerability: AnswerableDecisions
    let onChoose: (String) async -> ReplyFeedback?
    @State private var showsComposer = false
    @FocusState private var editorFocused: Bool

    private var isSubmitting: Bool { reply.submitting.contains(message.id) }
    private var hasDraft: Bool { !(reply.drafts[message.id] ?? "").isEmpty }
    private var draft: Binding<String> {
        Binding(get: { reply.drafts[message.id] ?? "" }, set: { reply.drafts[message.id] = $0 })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if answerability.permitsReply(to: message) {
                if let feedback = reply.errors[message.id] {
                    Label(hasDraft ? feedback.text : feedback.choiceText,
                        systemImage: "exclamationmark.circle")
                        .font(.callout).foregroundStyle(.red)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if showsComposer || hasDraft {
                    composer
                } else {
                    HStack(spacing: 16) {
                        Button(L("Write a reply"), systemImage: "arrowshape.turn.up.left") {
                            showsComposer = true
                            editorFocused = true
                        }
                        .buttonStyle(.borderless).disabled(isSubmitting)
                        if message.isDismissable { DismissAskMenu(messageID: message.id, reply: reply) }
                    }
                }
                if isSubmitting { ProgressView(L("Sending…")).controlSize(.small) }
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(L("Reply with your own instruction…"), text: draft, axis: .vertical)
                .textFieldStyle(.roundedBorder).lineLimit(2...5)
                .focused($editorFocused).disabled(isSubmitting)
                .accessibilityIdentifier("history.reply.\(message.id.rawValue)")
            if editorFocused {
                sendButton.keyboardShortcut(.return, modifiers: .command)
            } else {
                sendButton
            }
        }
    }

    private var sendButton: some View {
        Button(L("Send reply")) { send(draft.wrappedValue) }
            .disabled(isSubmitting
                || draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .accessibilityIdentifier("history.send.\(message.id.rawValue)")
    }

    private func send(_ text: String) {
        guard answerability.permitsReply(to: message) else { return }
        Task { await reply.send(text, for: message.id) { choice, _ in await onChoose(choice) } }
    }
}
