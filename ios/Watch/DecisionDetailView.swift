// One decision on the Watch: the question, its deadline, then every option. Choosing an option
// opens the confirm sheet; Send there hands the answer to the iPhone (two taps, every priority).
// Exports DecisionDetailView. Dependencies: SwiftUI, WatchStore, ConfirmSheet, AnswerResultView.

import SwiftUI

struct DecisionDetailView: View {
    let id: String
    /// A notification button's option: the confirm sheet opens on it, and Send is still the boss's.
    var initialChoice: String?
    /// Called once the confirm sheet opened on `initialChoice`, so it is offered only once.
    var offered: () -> Void = {}
    @Environment(WatchStore.self) private var store
    @State private var pending: String?
    @State private var lastSeen: WatchDecision?

    var body: some View {
        Group {
            if let answer = store.answers[id], !answer.isSending {
                AnswerResultView(id: id, answer: answer, deadline: lastSeen?.deadline,
                                 retry: { if let lastSeen { store.answer(answer.choice, to: lastSeen) } })
            } else if let decision = store.decision(id) {
                content(decision)
            } else {
                WatchNotice(symbol: "clock", title: "No longer open",
                            message: "This decision was answered, expired or withdrawn elsewhere.")
            }
        }
        .onAppear {
            lastSeen = store.decision(id) ?? lastSeen
            let offer = initialChoice.flatMap { store.decision(id)?.options.contains($0) == true ? $0 : nil }
            pending = WatchDemo.confirming ?? offer
            if offer != nil { offered() }
        }
        .onChange(of: store.decision(id)) { _, decision in lastSeen = decision ?? lastSeen }
        .sheet(item: Binding(get: { pending.map(PendingChoice.init) }, set: { pending = $0?.choice })) { item in
            ConfirmSheet(choice: item.choice, origin: lastSeen?.origin ?? "") {
                pending = nil
                if let decision = store.decision(id) { store.answer(item.choice, to: decision) }
            }
        }
    }

    private func content(_ decision: WatchDecision) -> some View {
        ScrollViewReader { reader in
            ScrollView { details(decision) }
                .onAppear { if WatchDemo.scrollsToOptions { reader.scrollTo(Self.optionsID, anchor: .bottom) } }
        }
    }

    private static let optionsID = "options"

    private func details(_ decision: WatchDecision) -> some View {
            VStack(alignment: .leading, spacing: 8) {
                DecisionHeader(decision: decision)
                Text(verbatim: decision.title).font(.body.weight(.semibold))
                if let excerpt = decision.excerpt {
                    Text(watchMarkdown(excerpt)).font(.footnote).foregroundStyle(.secondary)
                }
                DeadlineLine(deadline: WatchDeadline(decision))
                if !store.reachable { UnreachableBanner() }
                OptionButtons(decision: decision, sending: store.answers[id], enabled: store.reachable) {
                    pending = $0
                }
                .id(Self.optionsID)
            }
    }
}

private struct PendingChoice: Identifiable {
    let choice: String
    var id: String { choice }
}

/// Every option in the agent's order. While one is sending it shows progress and the rest lock;
/// a typed reply or a form is answered on the iPhone.
private struct OptionButtons: View {
    let decision: WatchDecision
    let sending: WatchAnswer?
    let enabled: Bool
    let choose: (String) -> Void

    var body: some View {
        VStack(spacing: 8) {
            switch decision.kind {
            case .choice:
                ForEach(decision.options, id: \.self) { option in
                    Button { choose(option) } label: { label(option) }
                        .disabled(!enabled || sending != nil)
                        .opacity(enabled ? 1 : 0.45)
                }
            case .text, .form:
                Label("Answer this on the iPhone", systemImage: "iphone")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(.top, 4)
    }

    @ViewBuilder
    private func label(_ option: String) -> some View {
        if case let .sending(choice, since) = sending, choice == option {
            TimelineView(.periodic(from: since, by: 1)) { context in
                HStack {
                    ProgressView().frame(width: 18)
                    Text(context.date.timeIntervalSince(since) < 8
                         ? "Sending “\(option)”…" : "Taking longer than expected")
                        .lineLimit(3)
                }
            }
        } else {
            Text(verbatim: option).frame(maxWidth: .infinity)
        }
    }
}
