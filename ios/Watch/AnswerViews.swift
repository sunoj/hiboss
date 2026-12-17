// The confirm step before an answer is sent, and what became of it.
// Exports ConfirmSheet and AnswerResultView. Dependencies: SwiftUI, WatchStore, WatchShared.

import SwiftUI

/// The chosen label large and in quotes, the recipient, then Send. No primary action:
/// Double Tap and the Action button never send an answer.
struct ConfirmSheet: View {
    let choice: String
    let origin: String
    let send: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                Text(verbatim: "“\(choice)”").font(.title3.weight(.semibold)).multilineTextAlignment(.center)
                if !origin.isEmpty {
                    Text("To \(origin)").font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Button("Send", action: send).tint(.blue)
                Button("Cancel", role: .cancel) { dismiss() }
            }
        }
    }
}

struct AnswerResultView: View {
    let id: String
    let answer: WatchAnswer
    let deadline: Date?
    let retry: () -> Void
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                content
                if let next = store.decisions.first(where: { $0.id != id }) {
                    NavigationLink(value: next.id) { Label("Next decision", systemImage: "chevron.right") }
                        .simultaneousGesture(TapGesture().onEnded { store.dismissAnswer(for: id) })
                }
            }
            .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder
    private var content: some View {
        switch answer {
        case let .sent(choice, at):
            Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(.green)
            Text("Sent").font(.headline)
            Text(verbatim: "“\(choice)”").font(.body.weight(.semibold))
            Text("HiBoss accepted it at \(at.formatted(date: .omitted, time: .shortened)) · answered on this Watch")
                .font(.footnote).foregroundStyle(.secondary)
        case let .closed(choice):
            Image(systemName: "clock").font(.title).foregroundStyle(.secondary)
            Text("No longer open").font(.headline)
            Text("It was answered, expired or withdrawn first. “\(choice)” was not sent.")
                .font(.footnote).foregroundStyle(.secondary)
        case let .failed(choice, reason):
            Image(systemName: "exclamationmark.triangle.fill").font(.title).foregroundStyle(.orange)
            Text("Not sent").font(.headline)
            Text(failure(choice, reason)).font(.footnote).foregroundStyle(.secondary)
            if reason != .signedOut { Button("Retry", action: retry).tint(.orange) }
            Button("Back") { store.dismissAnswer(for: id) }
        case .sending:
            ProgressView()
        }
    }

    private func failure(_ choice: String, _ reason: WatchAnswer.Failure) -> String {
        let why: String = switch reason {
        case .unreachable: String(localized: "“\(choice)” didn't reach HiBoss: the iPhone isn't reachable.")
        case .busy: String(localized: "Another answer to this decision is being sent from the iPhone.")
        case .signedOut: String(localized: "HiBoss isn't connected on the iPhone.")
        case let .other(message): String(localized: "“\(choice)” didn't reach HiBoss: \(message)")
        }
        guard let deadline, deadline > .now else { return why }
        return why + " " + String(localized: "Still open until \(deadline.formatted(date: .omitted, time: .shortened)).")
    }
}
