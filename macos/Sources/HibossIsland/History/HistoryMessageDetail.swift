// Notification window for one message: the thread scrolls, and an open decision's choices stay
// pinned below it as the sheet's primary actions, however long the message is.
// Exports: HistoryMessageDetail and HistoryDecisionFooter; drafts and expansion stay in the row.
// Dependencies: SwiftUI, HibossKit, HistoryThreadRow, HistoryDecisionChoices, AttentionReplyState.

import HibossKit
import SwiftUI

extension HistoryMessage {
    func isDirectAnswer(_ candidate: HistoryMessage) -> Bool {
        candidate.direction == "boss_to_agent" && candidate.replyTo == id.rawValue
    }
}

struct HistoryMessageDetail: View {
    let message: HistoryMessage
    @ObservedObject var reply: AttentionReplyState
    var answerability: AnswerableDecisions = .loading
    let onChoose: (String) async -> ReplyFeedback?
    @Environment(\.dismiss) private var dismiss
    var replies: [HistoryMessage] = []
    @State private var isExpanded = true

    var thread: MessageThread {
        let answers = message.isDecision && !message.options.isEmpty
            ? replies.filter(message.isDirectAnswer) : replies
        return MessageThread(message: message, replies: answers)
    }

    var needsDecisionRefresh: Bool {
        message.isDecision && !message.options.isEmpty && message.metadata?.isExpired != true
            && message.status != "expired" && answerability.state(for: message.id) == .closed
            && !replies.contains(where: message.isDirectAnswer)
    }

    /// Choices move to the footer only while the decision can still be answered; a closed one
    /// keeps its read-only outcome inline, as in the stream.
    var choosesInFooter: Bool {
        message.isDecision && message.metadata?.form == nil && answerability.state(for: message.id) == .open
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                HistoryThreadRow(thread: thread, detailReplies: replies,
                    answerability: answerability, showsChoices: !choosesInFooter, reply: reply,
                    isExpanded: $isExpanded, isSearching: false, onCollapse: {}, onChoose: answer)
                    .padding(.horizontal, 20)
            }
            .defaultScrollAnchor((reply.drafts[message.id] ?? "").isEmpty ? .top : .bottom)
            if choosesInFooter {
                Divider()
                HistoryDecisionFooter(item: AttentionItem(message: message, group: .waitingOnYou),
                    reply: reply, answerability: answerability, choose: choose, answer: answer)
            }
        }
        .frame(minWidth: 360, idealWidth: 520, minHeight: 320, idealHeight: 520)
        .navigationTitle(L("Message details"))
        .toolbar {
            // Esc closes; the choices, not Close, are the sheet's prominent actions.
            ToolbarItem(placement: .cancellationAction) {
                Button(L("Close")) { dismiss() }
            }
        }
    }

    private func answer(_ text: String) async -> ReplyFeedback? {
        let feedback = await onChoose(text)
        if feedback == nil { dismiss() }
        return feedback
    }

    private func choose(_ option: String) {
        Task { await reply.send(option, for: message.id) { choice, _ in await answer(choice) } }
    }
}

/// The open decision on the sheet's bar material: its question, so a long message never hides
/// what is being decided, then the choices, the default, any error and a written reply.
struct HistoryDecisionFooter: View {
    let item: AttentionItem
    @ObservedObject var reply: AttentionReplyState
    let answerability: AnswerableDecisions
    let choose: (String) -> Void
    let answer: (String) async -> ReplyFeedback?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: item.message.messageText.title).font(.headline)
                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            HistoryDecisionChoices(item: item, isSubmitting: reply.submitting.contains(item.id), onChoose: choose)
            if let option = item.defaultOption {
                DecisionDefaultLine(option: option, expiresAt: item.expiresAt, now: Date())
            }
            if let error = reply.errors[item.id]?.choiceText {
                Text(error).font(.caption).foregroundStyle(TodayStyle.signal)
            }
            HistoryReplyActions(message: item.message, reply: reply, answerability: answerability,
                onChoose: answer)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        // A light accent wash marks the footer as the place the sheet asks for an answer.
        .background(Color.accentColor.opacity(0.07))
        .background(.bar)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("message-detail.choices")
    }
}
