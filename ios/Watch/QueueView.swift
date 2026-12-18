// The decision queue the Watch app opens on: the iPhone's open decisions in its Home order.
// Exports QueueView. Dependencies: SwiftUI, WatchStore, WatchRoute, DecisionDetailView,
// MessageDetailView, WatchStyle.

import SwiftUI

struct QueueView: View {
    @Environment(WatchStore.self) private var store

    var body: some View {
        Group {
            if store.snapshot?.connected == false {
                WatchNotice(symbol: "iphone.slash", title: "Not signed in",
                            message: "Connect HiBoss on the iPhone to answer from the Watch.")
            } else if store.decisions.isEmpty {
                empty
            } else {
                list
            }
        }
        .navigationTitle(store.decisions.isEmpty ? Text("Decisions")
                         : Text("Decisions · \(store.decisions.count)"))
        .navigationDestination(for: WatchRoute.self) { route in
            switch route {
            case let .decision(id): DecisionDetailView(id: id)
            case let .message(id, choice, _): MessageDetailView(id: id, choice: choice)
            }
        }
    }

    private var list: some View {
        List {
            if !store.reachable { UnreachableBanner() }
            ForEach(store.decisions) { decision in
                NavigationLink(value: WatchRoute.decision(decision.id)) { QueueRow(decision: decision) }
            }
            if let age = store.snapshot?.generatedAt {
                SnapshotAge(generatedAt: age).listRowBackground(Color.clear)
            }
        }
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 10) {
                if !store.reachable { UnreachableBanner() }
                Image(systemName: "checkmark").font(.title2).foregroundStyle(.secondary)
                Text("Nothing waiting").font(.headline)
                Text("Agents' questions show up here and on the wrist as they arrive.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let last = store.lastAnswered {
                    Text("Last answered \(last.formatted(date: .omitted, time: .shortened))")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.top, 8)
        }
    }
}

private struct QueueRow: View {
    let decision: WatchDecision
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            DecisionHeader(decision: decision)
            Text(verbatim: decision.title).font(.body.weight(.semibold)).lineLimit(2)
                .foregroundStyle(dimmed ? .secondary : .primary)
            DeadlineLine(deadline: WatchDeadline(decision))
        }
        .padding(.vertical, 4)
    }
}

/// "Updated 2 min ago": how old the iPhone's list is.
private struct SnapshotAge: View {
    let generatedAt: Date

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            Text("Updated \(generatedAt, format: .relative(presentation: .named))")
                .font(.footnote).foregroundStyle(.secondary)
                .id(context.date)
        }
    }
}
