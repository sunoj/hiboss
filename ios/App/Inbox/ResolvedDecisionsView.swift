// Handled decisions: a dedicated list pushed from the Inbox footer.
// Exports: ResolvedDecisionsView, ResolvedDayGrouping.
// Dependencies: SwiftUI, HibossKit, InboxStore, DecisionSettlement.

import HibossKit
import SwiftUI

struct ResolvedDayGroup: Identifiable, Equatable {
    let day: Date
    var id: Date { day }
    let messages: [HistoryMessage]
}

enum ResolvedDayGrouping {
    /// Newest day first; within a day, newest decision first.
    static func groups(
        from messages: [HistoryMessage],
        calendar: Calendar = .current
    ) -> [ResolvedDayGroup] {
        let grouped = Dictionary(grouping: messages) { message in
            calendar.startOfDay(for: message.createdDate ?? .distantPast)
        }
        return grouped.keys.sorted(by: >).map { day in
            let ordered = (grouped[day] ?? []).sorted {
                ($0.createdDate ?? .distantPast) > ($1.createdDate ?? .distantPast)
            }
            return ResolvedDayGroup(day: day, messages: ordered)
        }
    }
}

/// Pushed by value like every other route. An `isPresented`-based destination in the same
/// stack swallowed subsequent value pushes, so tapping any row re-opened this screen.
struct ResolvedRoute: Hashable {}

struct ResolvedDecisionsView: View {
    @ObservedObject var store: InboxStore

    var cards: [HistoryMessage] {
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_RESOLVED_EMPTY"] == "1" {
            return []
        }
        return store.settledCards
    }

    private var groups: [ResolvedDayGroup] {
        ResolvedDayGrouping.groups(from: cards)
    }

    var body: some View {
        ListStateView(
            isLoading: !store.didLoad || store.isRefreshing, error: store.loadError,
            isEmpty: cards.isEmpty, emptyIcon: "checkmark.circle",
            emptyTitle: String(localized: "No handled decisions"),
            emptyDetail: String(localized: "Handled decisions will appear here."),
            hasLoaded: store.didLoad,
            onRetry: { await store.refresh() }
        ) { list }
        .hbReadableWidth()
        .navigationTitle("Resolved")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.refresh() }
    }

    private var list: some View {
        List {
            ForEach(groups) { group in
                Section {
                    ForEach(group.messages) { message in
                        RouteLink(value: message.id) {
                            ResolvedDecisionRow(
                                message: message,
                                settlement: store.settlement(for: message.id),
                                date: settledDate(message)
                            )
                        }
                        OptionMediaComparison(
                            options: message.options,
                            media: message.metadata?.optionMedia ?? [], metadata: message.metadata,
                            settlement: store.settlement(for: message.id)
                        )
                    }
                } header: {
                    TimelineView(.everyMinute) { _ in
                        Text(verbatim: RelativeTime.absolute(from: group.day, includesTime: false))
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    /// Prefer the reply's time — that's when the decision was handled.
    private func settledDate(_ message: HistoryMessage) -> Date? {
        if let reply = store.history.first(where: { $0.replyTo == message.id.rawValue }),
           let date = reply.createdDate {
            return date
        }
        return message.createdDate
    }
}

struct ResolvedDecisionRow: View {
    let message: HistoryMessage
    let settlement: DecisionSettlement?
    let date: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(verbatim: message.displayName)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let date {
                    RecordedTimeText(date: date)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(verbatim: message.body)
                .font(.body)
                .foregroundStyle(.primary)
                .lineLimit(3)
            if let settlement {
                settlementBlock(settlement)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    private func settlementBlock(_ settlement: DecisionSettlement) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label { Text(verbatim: settlement.answer) } icon: { Image(systemName: settlement.symbol) }
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .symbolRenderingMode(.hierarchical)
            if settlement.dismissed == nil {
                OptionDescriptionText(text: message.metadata?.optionDescription(for: settlement.answer))
            }
            settlement.attribution
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
