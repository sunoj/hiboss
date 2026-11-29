// Sessions history switches between day-grouped messages and completed decisions.
// Uses the current column's route selection to open a conversation or decision.

import HibossKit
import SwiftUI

struct SessionsHistoryView: View {
    @ObservedObject var store: InboxStore
    @Binding var completed: Bool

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
        .navigationTitle("History")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
        }
    }
}
