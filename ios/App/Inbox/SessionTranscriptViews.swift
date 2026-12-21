// SMS-style rows for a session stream: bubbles, decisions, automatic replies, step runs, time stamps.
// Exports: SessionTranscriptItemView and the bubble / system / time subviews.
// Dependencies: SwiftUI, HibossKit SessionEvent, SessionTranscriptLayout, InboxStore.

import HibossKit
import SwiftUI

struct SessionTranscriptItemView: View {
    let item: SessionTranscriptItem
    @ObservedObject var store: InboxStore
    var sessionAgent: String? = nil
    let onChoose: (String, MessageID) -> Void

    var body: some View {
        switch item {
        case let .time(_, date):
            SessionTimeSeparator(date: date)
        case let .bubble(event, style):
            if let decision = decision(for: event) {
                SessionDecisionBubble(event: event, style: style, message: decision, store: store,
                                      sessionAgent: sessionAgent) {
                    onChoose($0, decision.id)
                }
            } else {
                SessionBubbleView(event: event, style: style, attachment: historyAttachment(for: event),
                                  content: historyContent(for: event), message: event.messageId.flatMap {
                    store.message(for: MessageID(rawValue: $0))
                })
            }
        case let .steps(_, events):
            SessionStepsRow(events: events)
        case let .notice(event):
            SessionSystemLine(event: event)
                .foregroundStyle(Theme.negative)
        case let .dismissal(event, reason):
            ResolvedBanner(settlement: DecisionSettlement(answer: reason.outcomeTitle, source: nil,
                                                          dismissed: reason),
                           date: ISODate.parse(event.createdAt))
        case let .automatic(event):
            SessionAutomaticReplyLine(event: event)
        }
    }

    /// Prefer the current history metadata; the bubble also supports uncached stream messages.
    private func historyAttachment(for event: SessionEvent) -> MessageAttachment? {
        guard let raw = event.messageId else { return nil }
        return store.message(for: MessageID(rawValue: raw))?.metadata?.attachment
    }

    private func historyContent(for event: SessionEvent) -> String? {
        guard let raw = event.messageId else { return nil }
        return store.message(for: MessageID(rawValue: raw))?.content
    }

    /// The agent decision behind a message event, when history still holds it.
    private func decision(for event: SessionEvent) -> HistoryMessage? {
        guard let raw = event.messageId,
              let message = store.message(for: MessageID(rawValue: raw)),
              message.isDecision
        else {
            return nil
        }
        return message
    }
}

/// A timeout default in the transcript, worded and marked like every other settled decision.
struct SessionAutomaticReplyLine: View {
    let event: SessionEvent

    var body: some View {
        let settlement = DecisionSettlement(answer: event.displayBody, source: nil, isAutoDefault: true)
        ResolvedBanner(settlement: settlement, date: ISODate.parse(event.createdAt))
        .accessibilityIdentifier("session-automatic-reply")
    }
}

struct SessionTimeSeparator: View {
    let date: Date

    var body: some View {
        RecordedTimeText(date: date)
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Space.s)
            .accessibilityAddTraits(.isHeader)
    }

}

struct SessionSystemLine: View {
    let event: SessionEvent
    @State private var expanded = false

    var body: some View {
        VStack(spacing: Space.xxs) {
            Text(verbatim: shown)
                .font(bodyFont)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
            if isLong {
                Button(expanded ? String(localized: "Show less") : String(localized: "Show more")) {
                    expanded.toggle()
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .buttonStyle(.plain)
                .accessibilityIdentifier("system-line-expand")
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, Space.xl)
        .padding(.vertical, Space.xs)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("session-system-line")
    }

    private var fullText: String { SessionTranscriptLayout.systemLabel(for: event) }
    private var isLong: Bool { fullText.count > SessionTranscriptLayout.collapseLimit }
    private var shown: String {
        expanded ? fullText : SessionTranscriptLayout.collapsed(fullText)
    }

    private var bodyFont: Font {
        event.isRawOutput ? .footnote.monospaced() : .caption
    }
}

struct SessionBubbleView: View {
    let event: SessionEvent
    let style: SessionBubbleStyle
    var attachment: MessageAttachment? = nil
    var content: String? = nil
    var message: HistoryMessage? = nil

    private var agentAttachment: MessageAttachment? {
        guard event.kind == "message", event.direction == "agent_to_boss" else { return nil }
        return attachment ?? event.messageAttachment
    }

    private var hasInlineImages: Bool {
        MediaMarkdown.segments(content ?? event.messageContent ?? "").contains {
            if case .image = $0 { return true }
            return false
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if style.isOutgoing { Spacer(minLength: Space.xxl) }
            bubbleColumn
            if !style.isOutgoing { Spacer(minLength: Space.xxl) }
        }
        .padding(.top, style.isFirstInGroup ? Space.s : Space.xxs)
        .padding(.bottom, style.isLastInGroup ? Space.xs : Space.xxs)
        .accessibilityElement(children: agentAttachment == nil && !hasInlineImages ? .combine : .contain)
        .accessibilityLabel(Text(verbatim: accessibilityText))
        .accessibilityIdentifier(style.isOutgoing ? "session-bubble-outgoing" : "session-bubble-incoming")
    }

    private var bubbleColumn: some View {
        VStack(alignment: style.isOutgoing ? .trailing : .leading, spacing: Space.xxs) {
            if style.showsSender {
                Text(verbatim: SessionTranscriptLayout.actorLabel(for: event))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Space.s)
            }
            bubbleBody
        }
    }

    private var bubbleBody: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if event.direction == "agent_to_boss", event.kind == "message" {
                let text = MessageText(body: event.displayBody, content: content ?? event.messageContent)
                Text(MessageMarkdown.plainLinks(text.title)).font(.body.weight(.semibold))
                if let details = text.content {
                    MediaMarkdownView(details).font(.body).foregroundStyle(textColor)
                }
            } else {
                Text(MessageMarkdown.plainLinks(event.displayBody)).font(.body).foregroundStyle(textColor)
                    .textSelection(.enabled)
            }
            if let agentAttachment {
                MessageAttachmentView(attachment: agentAttachment)
            }
            if let message { MessageReactions(message: message) }
        }
            .padding(.horizontal, Space.s)
            .padding(.vertical, Space.xs)
            .padding(.leading, style.isOutgoing || !style.isLastInGroup ? 0 : Space.xxs)
            .padding(.trailing, style.isOutgoing && style.isLastInGroup ? Space.xxs : 0)
            .background(fill, in: SessionChatBubble(style: style))
    }

    private var fill: Color {
        style.isOutgoing ? Theme.liveSoft : Theme.surface
    }

    private var textColor: Color {
        Theme.ink
    }

    private var accessibilityText: String {
        [SessionTranscriptLayout.directionLabel(for: event), SessionTranscriptLayout.actorLabel(for: event),
         event.displayBody, MessageCardFences.plainText(content ?? event.messageContent ?? "")].filter { !$0.isEmpty }
            .formatted(.list(type: .and, width: .narrow))
    }
}

struct SessionChatBubble: Shape {
    var style: SessionBubbleStyle

    func path(in rect: CGRect) -> Path {
        let tail: CGFloat = style.isLastInGroup ? 7 : 0
        let bubble = CGRect(
            x: style.isOutgoing ? 0 : tail,
            y: 0,
            width: max(0, rect.width - tail),
            height: rect.height
        )
        var path = cornerRadii.path(in: bubble)
        if style.isLastInGroup {
            let tailRect = CGRect(
                x: style.isOutgoing ? rect.maxX - tail : 0,
                y: rect.maxY - 13,
                width: tail,
                height: 13
            )
            path.addPath(SessionBubbleTail(isOutgoing: style.isOutgoing).path(in: tailRect))
        }
        return path
    }

    private var cornerRadii: UnevenRoundedRectangle {
        let r = Radius.large
        let tight = Radius.small
        if style.isOutgoing {
            return UnevenRoundedRectangle(
                topLeadingRadius: r,
                bottomLeadingRadius: r,
                bottomTrailingRadius: style.isLastInGroup ? Radius.small : tight,
                topTrailingRadius: style.isFirstInGroup ? r : tight,
                style: .continuous
            )
        }
        return UnevenRoundedRectangle(
            topLeadingRadius: style.isFirstInGroup ? r : tight,
            bottomLeadingRadius: style.isLastInGroup ? Radius.small : tight,
            bottomTrailingRadius: r,
            topTrailingRadius: r,
            style: .continuous
        )
    }
}

struct SessionBubbleTail: Shape {
    var isOutgoing: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        if isOutgoing {
            path.move(to: CGPoint(x: 0, y: rect.height * 0.15))
            path.addCurve(
                to: CGPoint(x: rect.maxX, y: rect.maxY),
                control1: CGPoint(x: rect.maxX * 0.15, y: rect.height * 0.55),
                control2: CGPoint(x: rect.maxX * 0.85, y: rect.height * 0.75)
            )
            path.addQuadCurve(
                to: CGPoint(x: 0, y: rect.height * 0.62),
                control: CGPoint(x: rect.maxX * 0.2, y: rect.maxY)
            )
        } else {
            path.move(to: CGPoint(x: rect.maxX, y: rect.height * 0.15))
            path.addCurve(
                to: CGPoint(x: 0, y: rect.maxY),
                control1: CGPoint(x: rect.maxX * 0.85, y: rect.height * 0.55),
                control2: CGPoint(x: rect.maxX * 0.15, y: rect.height * 0.75)
            )
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.height * 0.62),
                control: CGPoint(x: rect.maxX * 0.8, y: rect.maxY)
            )
        }
        path.closeSubpath()
        return path
    }
}
