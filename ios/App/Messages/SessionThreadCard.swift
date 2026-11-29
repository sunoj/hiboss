// One chronological conversation card, including boss answers and agent follow-ups.
// Exports SessionThreadCard and SessionConversation; uses shared decision controls and reactions.

import HibossKit
import SwiftUI

struct SessionConversation: View {
    let presentation: SessionThreads
    @ObservedObject var store: InboxStore
    let sessionAgent: String?
    let onChoose: (String, MessageID) -> Void
    let onExpand: (MessageID) -> Void
    var focusedMessage: MessageID?
    var notes: [SessionNote] = []
    var notesAPI: (any SessionNotesServing)?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if !presentation.needsYou.isEmpty {
                SessionPinnedDecisions(threads: presentation.needsYou, focusedMessage: focusedMessage, onExpand: onExpand) {
                    pendingThread($0)
                }
            }
            let rows = presentation.rows(notes: notesAPI == nil ? [] : notes)
            if !rows.isEmpty {
                let singleDay = rows.filter {
                    if case .day = $0 { return true }
                    return false
                }.count == 1
                ForEach(rows) { row in
                    switch row {
                    case let .day(date):
                        if !singleDay || !Calendar.current.isDateInToday(date) { dayLabel(date) }
                    case let .card(card):
                        SessionThreadCard(card: card, store: store, notes: notes)
                    case let .note(note):
                        if let notesAPI { SessionNoteBubble(note: note, api: notesAPI) }
                    case let .asked(thread):
                        SessionAskedMarker(thread: thread)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func pendingThread(_ thread: MessageThread) -> some View {
        if thread.entries.isEmpty {
            pendingDecision(thread).id(thread.id)
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                pendingDecision(thread).id(thread.id)
                ForEach(thread.entries) { entry in
                    SessionThreadCard(card: .init(threads: [thread]), store: store, notes: notes)
                        .entryRow(entry, root: thread.message).id(entry.id)
                        .padding(.leading, Space.m).padding(.horizontal, Space.m)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("needs-thread-\(thread.id.rawValue)")
        }
    }

    private func pendingDecision(_ thread: MessageThread) -> some View {
        let agent = thread.message.agentName
        return DecisionTicket(message: thread.message, projectLine: nil,
                              agent: agent == sessionAgent ? nil : SessionAgentDisplay.name(agent),
                              store: store) {
            onChoose($0, thread.id)
        }
    }

    private func dayLabel(_ date: Date) -> some View {
        Group {
            if Calendar.current.isDateInToday(date) { Text("Today") }
            else if Calendar.current.isDateInYesterday(date) { Text("Yesterday") }
            else { Text(date, format: .dateTime.month(.abbreviated).day()) }
        }.font(.caption).foregroundStyle(Theme.ink2).accessibilityAddTraits(.isHeader)
    }
}

struct SessionThreadCard: View {
    let card: SessionThreads.Card
    @ObservedObject var store: InboxStore
    var notes: [SessionNote] = []

    private var root: HistoryMessage { card.threads[0].message }
    private var isPlainUpdate: Bool {
        card.threads.allSatisfy { !$0.isBoss && !$0.message.isDecision && $0.entries.isEmpty }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            sender
            ForEach(card.threads) { thread in
                messageRow(thread.message, showsTime: !isPlainUpdate || thread.id != card.id).id(thread.id)
                OptionMediaComparison(options: thread.message.options,
                                      media: thread.message.metadata?.optionMedia ?? [],
                                      metadata: thread.message.metadata,
                                      settlement: store.settlement(for: thread.id))
                if store.answerability(for: thread.id) != .open {
                    ResolvedOptionList(options: thread.message.options, metadata: thread.message.metadata,
                                       settlement: recordedAnswer(thread))
                }
                ForEach(thread.entries) { entry in
                    entryRow(entry, root: thread.message).id(entry.id).padding(.leading, Space.m)
                }
                if thread.replies.isEmpty, let settlement = store.settlement(for: thread.id) {
                    ResolvedBanner(settlement: settlement, date: nil)
                        .accessibilityIdentifier("transcript-answer-\(thread.id.rawValue)")
                } else if thread.replies.isEmpty, thread.message.isDecision,
                          let label = store.answerability(for: thread.id).label {
                    Text(verbatim: label).font(.footnote).foregroundStyle(Theme.ink2)
                }
            }
        }
        .padding(isPlainUpdate ? 0 : Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isPlainUpdate ? .clear : Theme.surface, in: RoundedRectangle(cornerRadius: Radius.large))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(card.threads[0].message.isDecision
            ? "transcript-decision-\(card.id.rawValue)" : "thread-\(card.id.rawValue)")
    }

    private var sender: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
            Text(verbatim: card.threads[0].isBoss ? String(localized: "You")
                 : SessionAgentDisplay.name(root.agentName) ?? String(localized: "Agent"))
                .font(.footnote.weight(.semibold))
            if isPlainUpdate, let date = root.createdDate {
                Text(verbatim: "·").accessibilityHidden(true)
                RecordedTimeText(date: date)
            }
        }
        .font(.footnote)
        .foregroundStyle(Theme.ink2)
    }

    @ViewBuilder fileprivate func entryRow(_ entry: HistoryMessage, root: HistoryMessage) -> some View {
        if entry.direction == "boss_to_agent", let settlement = settlement(entry, root: root) {
            VStack(alignment: .leading, spacing: Space.xs) {
                ResolvedBanner(settlement: settlement, date: entry.createdDate,
                               optionDescription: root.metadata?.optionDescription(for: entry.body))
                    .accessibilityIdentifier("transcript-answer-\(root.id.rawValue)")
                if let attachment = entry.metadata?.attachment {
                    MessageAttachmentView(attachment: attachment)
                }
                MessageReactions(message: entry)
                ThreadMessageDetails(message: entry)
            }.accessibilityElement(children: .contain)
                // A timeout default is the server's row, never the boss's outgoing bubble.
                .accessibilityIdentifier(settlement.isAutoDefault
                    ? "session-automatic-reply" : "session-bubble-outgoing")
        } else {
            VStack(alignment: .leading, spacing: Space.xxs) {
                if entry.agentName != root.agentName {
                    Text(verbatim: SessionAgentDisplay.name(entry.agentName) ?? String(localized: "Agent"))
                        .font(.caption.weight(.semibold))
                }
                messageRow(entry)
            }.accessibilityElement(children: .contain)
                .accessibilityIdentifier("followup-\(entry.id.rawValue)")
        }
    }

    private func messageRow(_ message: HistoryMessage, showsTime: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let quote = SessionNoteQuote.text(for: message.id.rawValue, notes: notes) {
                Text("Reply to note: \(quote)").font(.caption).foregroundStyle(Theme.ink2)
                    .lineLimit(1).accessibilityIdentifier("session-note-quote")
            }
            Text(MessageMarkdown.plainLinks(message.body)).font(.subheadline).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if let attachment = message.metadata?.attachment {
                MessageAttachmentView(attachment: attachment)
            }
            MessageReactions(message: message)
            if showsTime, let date = message.createdDate {
                RecordedTimeText(date: date).font(.caption).foregroundStyle(Theme.ink2)
            }
            ThreadMessageDetails(message: message)
        }.accessibilityElement(children: .contain)
            .accessibilityIdentifier("session-bubble-incoming")
    }

    /// The store's settlement, else the boss answer folded into this thread.
    private func recordedAnswer(_ thread: MessageThread) -> DecisionSettlement? {
        store.settlement(for: thread.id) ?? thread.entries.last { $0.direction == "boss_to_agent" }
            .flatMap { settlement($0, root: thread.message) }
    }

    private func settlement(_ reply: HistoryMessage, root: HistoryMessage) -> DecisionSettlement? {
        var result = DecisionSettlement(reply: reply)
        if root.metadata?.isExpired == true { result?.isAutoDefault = true }
        return result
    }
}

private struct ThreadMessageDetails: View {
    let message: HistoryMessage

    var body: some View {
        if SessionThreads.hasDetails(message) {
            DisclosureGroup {
                if let content = message.content, content != message.body {
                    MediaMarkdownView(content).font(.subheadline)
                }
                ForEach(message.metadata?.files ?? [], id: \.self) { file in
                    Text(verbatim: file).font(.footnote)
                }
            } label: {
                Text("Details").frame(minHeight: ControlMetric.minTap, alignment: .leading)
            }
        }
    }
}
