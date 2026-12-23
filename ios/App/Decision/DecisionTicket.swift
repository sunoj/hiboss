// A reusable open-decision ticket with deadline, equal keyed actions, and on-demand evidence.
// Dependencies: SwiftUI, HibossKit, DecisionTiming, and the shared priority palette.

import HibossKit
import SwiftUI

struct DecisionTicket: View {
    let message: HistoryMessage
    let projectLine: String?
    var agent: String?
    @ObservedObject var store: InboxStore
    let onChoose: (String) -> Void
    var today: TodayPresentation?
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var showsDetails = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openConnectionSettings) private var openSettings

    struct TodayPresentation {
        var position: String?
        var questionIdentifier = "decision-ticket-open"
        var minimumHeight: CGFloat = 0
        var showsContext = false
        var isMessageDetail = false
        var locked = false
        var unavailable: String?
        var open: (() -> Void)?
        var openSession: (() -> Void)?
        var next: (() -> Void)?
        var previous: (() -> Void)?
        /// Set once the decision is answered: the ticket shows the answer instead of live choices.
        var resolution: DecisionTicketResolution?
    }

    private var priority: MessagePriority { MessagePriority(raw: message.priority) }
    private var twoAcross: Bool { today != nil && message.options.count == 2 && !textSize.isAccessibilitySize }
    private var tint: Color { priority.textColor }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 22) }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            ticket(timing: DecisionTiming(message: message, now: context.date), now: context.date)
        }
        .closesOnRouteTakeover { showsDetails = false }
        .onChange(of: message.id) { showsDetails = false }
    }

    private func ticket(timing: DecisionTiming, now: Date) -> some View {
        VStack(alignment: .leading, spacing: today == nil ? 8 : 6) {
            header
            let provenance = [projectLine, agent].compactMap { $0 }.joined(separator: " · ")
            if !provenance.isEmpty {
                Text(verbatim: provenance).font(.footnote).foregroundStyle(Theme.ink2).lineLimit(1)
            }
            question
            // An answered ticket keeps the clock's line so nothing below it moves; the deadline no longer applies.
            DecisionTicketClock(timing: timing, now: now)
                .opacity(today?.resolution == nil ? 1 : 0)
                .accessibilityHidden(today?.resolution != nil)
                .animation(.easeOut(duration: 0.2), value: today?.resolution == nil)
            if showsDetails {
                DecisionTicketDetails(message: message, isMessageDetail: today?.isMessageDetail == true)
            }
            if today != nil || showsDetails, let attachment = message.metadata?.attachment {
                MessageAttachmentView(attachment: attachment)
            }
            // Every answer surface shows option images before its choices (Today and the session thread).
            if let media = message.metadata?.optionMedia, !media.isEmpty {
                OptionMediaComparison(options: message.options, media: media, metadata: message.metadata,
                                      compact: today?.showsContext != true)
            }
            if let resolution = today?.resolution {
                DecisionTicketResolved(message: message, resolution: resolution, sideBySide: twoAcross)
                    .padding(.top, 4)
            } else {
                choices(timing: timing).padding(.top, 4)
                    .disabled(timing.deadline != nil && timing.expiresAt == nil)
                DecisionTicketDefault(message: message, timing: timing)
                AskDismissMenu(message: message, store: store)
                    .disabled(today?.locked == true)
                    .id(message.id)
                    .padding(.top, -Space.xs).padding(.bottom, -Space.s)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: today?.minimumHeight ?? 0, alignment: .topLeading)
        .background(ground, in: shape)
        .background(Theme.surface, in: shape)
        .overlay { shape.strokeBorder(tint.opacity(priority.isUrgent ? 0.32 : 0.18)) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("transcript-decision-\(message.id.rawValue)")
    }

    private var question: some View {
        let title = Text(verbatim: message.messageText.title)
            .font(.headline).fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("decision-ticket-question")
        return Group {
            if let today {
                Button(action: openDetails) {
                    title.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(today.questionIdentifier)
                .contextMenu {
                    if let openSession = today.openSession {
                        Button("View session", systemImage: "text.alignleft", action: openSession)
                            .accessibilityIdentifier("home-session-\(message.id.rawValue)")
                    }
                }
                .accessibilityActions {
                    if let openSession = today.openSession { Button("View session", action: openSession) }
                    if let next = today.next { Button("Next", action: next) }
                    if let previous = today.previous { Button("Previous", action: previous) }
                }
            } else {
                title
            }
        }
    }

    private var ground: Color {
        guard colorScheme == .dark else {
            return priority.isUrgent ? tint.opacity(0.09) : Theme.surface
        }
        switch priority {
        case .critical: return Color(red: 34 / 255, green: 14 / 255, blue: 13 / 255)
        case .high: return Color(red: 33 / 255, green: 22 / 255, blue: 10 / 255)
        case .normal, .low: return Color(white: 0.08)
        }
    }

    private var header: some View {
        HStack {
            Label {
                Text(String(localized: priority.localizedTitle)).textCase(.uppercase).tracking(0.8)
            } icon: {
                Image(systemName: glyph)
            }
            .font(.caption.weight(.bold)).foregroundStyle(tint)
            Spacer()
            if let position = today?.position {
                Text(verbatim: position).font(.footnote).foregroundStyle(Theme.ink2)
                    .accessibilityIdentifier("today-ticket-position")
            }
            Button(action: openDetails) {
                (showsDetails ? Text("Hide details") : Text("Details")).font(.footnote.weight(.semibold))
                    .frame(minHeight: ControlMetric.minTap)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Theme.link)
        }
        .frame(minHeight: 24)
        .padding(.vertical, -Space.xs)
    }

    private func openDetails() {
        if let open = today?.open { open() } else { showsDetails.toggle() }
    }

    private var glyph: String {
        switch priority {
        case .critical: "exclamationmark.octagon"
        case .high: "arrow.up.circle"
        case .normal: "circle"
        case .low: "arrow.down.circle"
        }
    }

    @ViewBuilder private func choices(timing: DecisionTiming) -> some View {
        if let today, let unavailable = today.unavailable, timing.deadline == nil || timing.expiresAt != nil {
            Text(verbatim: unavailable).font(.footnote).foregroundStyle(Theme.ink2)
        } else if let today, let open = today.open, message.metadata?.form != nil || message.options.isEmpty {
            Button(action: open) {
                if message.metadata?.form == nil { Text("Reply…") } else { Text("Answer…") }
            }
            .hbButton(.secondary).disabled(today.locked)
        } else if let form = message.metadata?.form {
            AskFormView(form: form, isSubmitting: store.replying[message.id] != nil) { answers, summary in
                if case .sent = await store.reply(summary, answers: answers, to: message.id) { return true }
                return false
            }
        } else {
            DecisionTicketOptionStack(sideBySide: twoAcross) {
                ForEach(Array(message.options.enumerated()), id: \.offset) { index, option in
                    let choice = option.trimmingCharacters(in: .whitespacesAndNewlines)
                    DecisionTicketOption(key: DecisionTicketOption.key(at: index), option: choice,
                                         detail: message.metadata?.optionDescription(for: option),
                                         isDefault: timing.isAutoDefault(option),
                                         submitting: store.replying[message.id] == choice,
                                         compactTile: twoAcross) {
                        onChoose(choice)
                    }
                }
            }
            .disabled(today?.locked == true
                || (store.replying[message.id] != nil && store.replyGate.locksControls(for: message.id)))
        }
        if store.replyGate.verificationTimedOut.contains(message.id) {
            Text("This is taking longer than expected.").font(.footnote).foregroundStyle(Theme.ink2)
        } else if store.replying[message.id] != nil && !store.replyGate.verifying.contains(message.id) {
            ReplyPendingNote(onSettings: openSettings)
        }
    }
}
