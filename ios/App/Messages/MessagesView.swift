// Full message history as a native list in Activity's messages segment.
// Exports: MessagesView bound to the shared InboxStore.
// Dependencies: SwiftUI, HibossKit, MessageThreading, HistoryRow.

import HibossKit
import SwiftUI

struct MessagesView: View {
    @ObservedObject var store: InboxStore

    var search = ""
    var sessionID: String? = nil
    var opensConversation = false
    @Environment(\.calendar) private var calendar

    private var messages: [HistoryMessage] {
        store.history.filter {
            (sessionID == nil || SessionGrouping.sessionKey(for: $0) == sessionID)
                && (search.isEmpty || [$0.body, $0.plainContent, $0.agentName, $0.sessionLabel]
                    .compactMap { $0 }.joined(separator: " ").localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        List {
            if messages.isEmpty {
                emptyState.listRowBackground(Theme.paper).listRowSeparator(.hidden)
            } else if opensConversation {
                ForEach(ResolvedDayGrouping.groups(from: messages, calendar: calendar)) { day in
                    Section {
                        ForEach(day.messages) { message in
                            RouteLink(value: SessionRoute(message: message, focus: true)) {
                                if message.direction == "boss_to_agent" {
                                    BossHistoryRow(message: message)
                                } else {
                                    HistoryRow(message: message, answerability: store.answerability(for: message.id))
                                }
                            }
                        }
                    } header: {
                        HStack {
                            dayLabel(day.day)
                            Spacer()
                            Text(day.messages.count, format: .number)
                        }
                    }
                }
            } else {
                ForEach(MessageThreading.items(from: messages)) { item in
                    RouteLink(value: item.id) { row(item) }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !messages.isEmpty {
                ListRefreshNotice(isRefreshing: !store.didLoad || store.isRefreshing, error: store.loadError,
                                  onRetry: { await store.refresh() })
            }
        }
        .refreshable { await store.refresh() }
    }

    private func dayLabel(_ day: Date) -> Text {
        if calendar.isDateInToday(day) { return Text("Today") }
        if calendar.isDateInYesterday(day) { return Text("Yesterday") }
        return Text(day, format: .dateTime.month().day().year())
    }

    private var emptyState: some View {
        ListStateView(
            isLoading: !store.didLoad || store.isRefreshing,
            error: store.loadError,
            isEmpty: true,
            emptyIcon: "tray",
            emptyTitle: String(localized: "No messages yet"),
            emptyDetail: String(localized: "Agent messages will appear here."),
            hasLoaded: store.didLoad,
            embedsInList: true,
            onRetry: { await store.refresh() }
        ) { EmptyView() }
    }

    @ViewBuilder
    private func row(_ item: MessageThreading.Item) -> some View {
        switch item {
        case let .agent(message, reply):
            let settlement = store.settlement(for: message.id)
            HistoryRow(message: message, answer: MessageThreading.bossAnswer(
                for: message, answer: reply?.body ?? settlement?.answer,
                isAutoDefault: reply?.metadata?.isAutoDefault == true || settlement?.isAutoDefault == true
            ), dismissed: reply?.metadata?.dismissed ?? settlement?.dismissed,
               answerability: store.answerability(for: message.id))
        case let .boss(message):
            BossHistoryRow(message: message)
        }
    }
}
