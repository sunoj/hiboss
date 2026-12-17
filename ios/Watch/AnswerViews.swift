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
        case let .closed(choice, closure):
            ClosedResult(choice: choice, closure: closure)
        case let .unconfirmed(choice):
            Image(systemName: "questionmark.circle.fill").font(.title).foregroundStyle(.orange)
            Text("Not confirmed").font(.headline)
            Text("“\(choice)” may have reached HiBoss; the iPhone didn't confirm it.")
                .font(.footnote).foregroundStyle(.secondary)
            Button("Check again", action: retry).tint(.orange)
            Button("Back") { store.dismissAnswer(for: id) }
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

/// How a decision closed, from the server's record. An automatic default is never shown as an
/// answer from the boss; a closure nobody can read says only that the decision is closed.
private struct ClosedResult: View {
    let choice: String
    let closure: WatchClosure?

    var body: some View {
        if let closure, closure.automatic {
            Image(systemName: "clock").font(.title).foregroundStyle(.secondary)
            Text("Expired").font(.headline)
            Text("Nobody answered in time. The default “\(closure.answer ?? "")” was taken automatically.")
                .font(.footnote).foregroundStyle(.secondary)
            Text("Not an answer from the boss").font(.caption2).padding(.horizontal, 8).padding(.vertical, 3)
                .background(.white.opacity(0.12), in: Capsule())
        } else if let closure, let answer = closure.answer {
            Image(systemName: "checkmark.circle").font(.title).foregroundStyle(.blue)
            Group {
                if let device = closure.device { Text("Answered on \(device)") } else { Text("Answered") }
            }
            .font(.headline)
            Text(verbatim: "“\(answer)”").font(.body.weight(.semibold))
            if answer != choice {
                Text("“\(choice)” was not sent.").font(.footnote).foregroundStyle(.secondary)
            }
        } else if closure != nil {
            Image(systemName: "clock").font(.title).foregroundStyle(.secondary)
            Text("Expired").font(.headline)
            Text("Nobody answered in time. “\(choice)” was not sent.").font(.footnote).foregroundStyle(.secondary)
        } else {
            Image(systemName: "clock").font(.title).foregroundStyle(.secondary)
            Text("No longer open").font(.headline)
            Text("It was answered, expired or withdrawn. The iPhone shows the answer.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
