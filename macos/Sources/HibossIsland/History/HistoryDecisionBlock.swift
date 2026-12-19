// Native choices and settlement labels driven by the shared thread outcome.
// Exports: HistoryDecisionBlock; submission stays keyed to the parent message.
// Dependencies: SwiftUI, HibossKit, HistoryOptionGrid, and HistoryReplyActions.

import HibossKit
import SwiftUI

struct HistoryDecisionBlock: View {
    let thread: MessageThread
    @ObservedObject var reply: AttentionReplyState
    var answerability: AnswerableDecisions = .loading
    let onChoose: (String) async -> ReplyFeedback?
    /// The session thread states the outcome in its banner, so it hides this line.
    var showsSettlement = true
    @State private var sendingOption: String?
    @Environment(\.askFormAnswer) private var answerForm
    @Environment(\.askFormDidAnswer) private var didAnswer
    /// Keeps the form on screen after acceptance so its "Answer sent" confirmation is seen.
    @State private var formSent = false

    private var message: HistoryMessage { thread.message }
    private var answerState: DecisionAnswerability { answerability.state(for: message.id) }
    private var displayedOutcome: ThreadOutcome { answerability.outcome(for: thread, at: .now) }
    private var isOpen: Bool { answerState == .open }
    private var isSubmitting: Bool { reply.submitting.contains(message.id) || sendingOption != nil }
    private var textOptions: [String] {
        message.options.filter { option in
            !(message.metadata?.optionMedia ?? []).contains {
                HistoryOptionSelection.matches($0.label, option)
            }
        }
    }

    var body: some View {
        if let form = message.metadata?.form, isOpen || formSent {
            AskFormView(form: form, isSubmitting: isSubmitting, onSubmit: { answers, summary in
                guard let answerForm else { return false }
                let accepted = await answerForm(answers, summary: summary, for: message.id, reply: reply)
                if accepted { formSent = true }
                return accepted
            }, onAnswered: didAnswer)
            .disabled(answerForm == nil)
            .accessibilityIdentifier("history.form.\(message.id.rawValue)")
        } else {
            options
        }
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 10) {
            HistoryOptionGrid(options: message.options, metadata: message.metadata,
                defaultOption: message.defaultOption, outcome: displayedOutcome,
                isSubmitting: isSubmitting || answerState != .open,
                sendingOption: sendingOption, choose: send)
            if !textOptions.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(textOptions.enumerated()), id: \.offset) { _, option in
                        textChoice(option)
                    }
                }
            }
            if showsSettlement { settlement }
            if answerState == .checking {
                Button(L("Checking…")) {}.disabled(true)
            } else if answerState == .closed, displayedOutcome == .none {
                Text(ResolvedBanner.title(for: displayedOutcome, message: message) ?? L("No longer open"))
                    .font(.caption).foregroundStyle(.secondary)
            }
            if isOpen {
                HistoryDecisionTiming(option: message.defaultOption, deadline: message.expirationDate)
                HistoryReplyActions(message: message, reply: reply,
                    answerability: answerability, onChoose: onChoose)
            }
        }
        .accessibilityIdentifier("history.actions.\(message.id.rawValue)")
    }

    @ViewBuilder
    private func textChoice(_ option: String) -> some View {
        if answerState != .closed {
            Button { send(option) } label: {
                HStack(spacing: 6) {
                    optionLabel(option)
                    if HistoryOptionSelection.matches(option, message.defaultOption) {
                        Text(L("default")).foregroundStyle(.secondary)
                    }
                    if sendingOption == option { ProgressView().controlSize(.small) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.bordered).disabled(isSubmitting || !isOpen)
        } else {
            let selected = HistoryOptionSelection.isSelected(option, outcome: displayedOutcome)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: HistoryOptionSelection.symbol(option, outcome: displayedOutcome))
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                optionLabel(option).foregroundStyle(selected ? Color.primary : .secondary)
                    .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func optionLabel(_ option: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: option)
            OptionDescriptionText(text: message.metadata?.optionDescription(for: option))
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var settlement: some View {
        switch displayedOutcome {
        case .autoSelected:
            Label(AnswerAttribution.autoSelected, systemImage: "clock.arrow.circlepath")
                .font(.caption).foregroundStyle(.secondary)
        case let .chosen(_, source):
            if let label = thread.newestReply?.metadata?.answeredBy?.displayLabel
                ?? AnswerSource.visibleLabel(source, hiding: "macos") {
                Text(AnswerAttribution.answeredOn(label))
                    .font(.caption).foregroundStyle(.secondary)
            }
        case .expired:
            Label(L("Expired without an answer"), systemImage: "clock")
                .font(.caption).foregroundStyle(.secondary)
        case let .dismissed(reason, _):
            Label(reason.outcomeTitle, systemImage: "xmark.circle")
                .font(.caption).foregroundStyle(.secondary)
        default:
            EmptyView()
        }
    }

    private func send(_ option: String) {
        guard answerability.permitsReply(to: message), !isSubmitting else { return }
        sendingOption = option
        Task {
            await reply.send(option, for: message.id) { text, _ in await onChoose(text) }
            sendingOption = nil
        }
    }
}

// One second-resolution clock drives both labels while the decision is visible.
private struct HistoryDecisionTiming: View {
    let option: String?
    let deadline: Date?
    @Environment(\.surfaceIsVisible) private var isVisible
    @State private var startedAt = Date()

    var body: some View {
        if let deadline {
            TimelineView(.periodic(from: startedAt, by: 1).paused(!isVisible)) { tick in
                if let option { defaultLine(option, now: tick.date) }
                let seconds = max(0, Int(ceil(deadline.timeIntervalSince(tick.date))))
                let time = Duration.seconds(seconds)
                Text(time.formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
        } else if let option {
            defaultLine(option, now: startedAt)
        }
    }

    private func defaultLine(_ option: String, now: Date) -> some View {
        Text(DecisionDefaultLine.text(option: option, expiresAt: deadline, now: now))
            .font(.caption).foregroundStyle(TodayStyle.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
