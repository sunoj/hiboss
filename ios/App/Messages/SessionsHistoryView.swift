// Sessions history switches between day-grouped messages and completed decisions.
// Uses the current column's route selection to open a conversation or decision.

import HibossKit
import SwiftUI

enum HistorySelection: Equatable {
    case conversation(SessionRoute)
    case decision(MessageID)
    case empty(completed: Bool)

    var listValue: AnyHashable? {
        switch self {
        case let .conversation(route): AnyHashable(route)
        case let .decision(id): AnyHashable(id)
        case .empty: nil
        }
    }
}

struct SessionsHistoryView: View {
    @ObservedObject var store: InboxStore
    @Binding var completed: Bool
    let showFirst: (HistorySelection, Bool) -> Void
    @Environment(\.calendar) private var calendar

    private var first: HistorySelection {
        let messages = completed ? ResolvedDecisionsView(store: store).cards : store.history
        guard let row = ResolvedDayGrouping.groups(from: messages, calendar: calendar).first?.messages.first else {
            return .empty(completed: completed)
        }
        return completed ? .decision(row.id) : .conversation(SessionRoute(message: row, focus: true))
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("History", selection: $completed) {
                Text("All messages").tag(false)
                Text("Completed").tag(true)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("history-segments")
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.xs)
            if completed {
                ResolvedDecisionsView(store: store)
            } else {
                MessagesView(store: store, opensConversation: true)
            }
        }
        .background(Theme.paper)
        .onAppear { showFirst(first, true) }
        .onChange(of: completed) { showFirst(first, true) }
        .onChange(of: first) { _, newest in showFirst(newest, false) }
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
        }
    }
}
