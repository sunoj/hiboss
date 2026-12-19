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
                    pendingDecision($0).id($0.id)
                }
            }
            let rows = presentation.rows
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
                        SessionThreadCard(card: card, store: store, notes: notes, sessionAgent: sessionAgent)
                    case let .entry(thread, entry):
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Label { Text(verbatim: thread.message.messageText.title) } icon: {
                                Image(systemName: "arrowshape.turn.up.left")
                            }
                                .font(.caption).foregroundStyle(Theme.ink2).lineLimit(1)
                            SessionThreadCard(card: .init(threads: [thread]), store: store, notes: notes)
                                .entryRow(entry, root: thread.message)
                        }
                        .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.large))
                        .id(entry.id)
                    case let .activity(item):
                        SessionTranscriptItemView(item: item, store: store, sessionAgent: sessionAgent,
                                                  onChoose: onChoose).id(item.id)
                    case let .note(note):
                        if let notesAPI { SessionNoteBubble(note: note, api: notesAPI) }
                    case let .asked(thread):
                        SessionAskedMarker(thread: thread)
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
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
    /// The session's own agent, already named in the header; its cards do not repeat the name.
    var sessionAgent: String? = nil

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
                ForEach(card.entries) { entry in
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
        .padding(Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.large))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(card.threads[0].message.isDecision
            ? "transcript-decision-\(card.id.rawValue)" : "thread-\(card.id.rawValue)")
    }

    /// Who wrote the card, only when it is not the session's own agent, then the time.
    private var senderName: String? {
        if card.threads[0].isBoss { return String(localized: "You") }
        guard root.agentName != sessionAgent || sessionAgent == nil else { return nil }
        return SessionAgentDisplay.name(root.agentName) ?? String(localized: "Agent")
    }

    @ViewBuilder private var sender: some View {
        let date = isPlainUpdate ? root.createdDate : nil
        if senderName != nil || date != nil {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                if let senderName { Text(verbatim: senderName).font(.footnote.weight(.semibold)) }
                if senderName != nil, date != nil { Text(verbatim: "·").accessibilityHidden(true) }
                if let date { RecordedTimeText(date: date) }
            }
            .font(.footnote)
            .foregroundStyle(Theme.ink2)
        }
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
                ThreadMessageBody(message: entry, store: store)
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
            SessionMessageDetailLink(message: message, store: store) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Text(MessageMarkdown.plainLinks(message.body)).font(.subheadline.weight(.semibold))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.caption).foregroundStyle(Theme.ink2)
                        .accessibilityHidden(true)
                }
            }
            if let attachment = message.metadata?.attachment {
                MessageAttachmentView(attachment: attachment)
            }
            MessageReactions(message: message)
            if showsTime, let date = message.createdDate {
                RecordedTimeText(date: date).font(.caption).foregroundStyle(Theme.ink2)
            }
            ThreadMessageBody(message: message, store: store)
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
        if result?.dismissed == nil, root.metadata?.isExpired == true { result?.isAutoDefault = true }
        return result
    }
}
