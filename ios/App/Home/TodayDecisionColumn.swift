// Today's detail column beside the decision cards when the window is wide.
// Exports: TodayDecisionColumn (the selected decision or a prompt), View.handsOffDecision(...) and
// EnvironmentValues.selectedDecision, which marks the open decision's card.
// Dependencies: SwiftUI, HibossKit, MessageDetailView and SessionMessagesView.

import HibossKit
import SwiftUI

struct TodayDecisionColumn: View {
    @ObservedObject var inbox: InboxStore
    let decisionID: MessageID?
    let sessionAPI: (any SessionStreamServing)?
    @ObservedObject var panels: PanelsModel
    let watchingVisible: Bool

    var body: some View {
        NavigationStack {
            Group {
                if let tile = panels.selectedTile ?? (watchingVisible ? panels.visibleTiles.first : nil) {
                    HomePanelDetail(tile: tile, model: panels).id(tile.id)
                } else if let decisionID {
                    MessageDetailView(store: inbox, messageID: decisionID, showsTodayTicket: true, fromToday: true)
                } else {
                    ContentUnavailableView(
                        "Select a decision", systemImage: "checklist",
                        description: Text("Its details open here.")
                    ).accessibilityIdentifier("today-detail-placeholder")
                }
            }
            .navigationDestination(for: SessionRoute.self) {
                SessionMessagesView(route: $0, api: sessionAPI, store: inbox, panels: panels,
                                    showsConnectionIndicator: false)
            }
        }
        // A new decision starts a fresh stack rather than inheriting the last one's pushed session.
        .id(decisionID)
    }
}

struct TodayColumnTicket: View {
    @ObservedObject var store: InboxStore
    let message: HistoryMessage
    let reportError: (String?) -> Void
    @State private var showsDetails = false

    var body: some View {
        DecisionTicket(message: message, projectLine: message.sessionLabel, agent: message.displayName,
                       store: store, onChoose: { choice in
                           Task { reportError(await store.replyWithFeedback(choice, to: message.id)) }
                       }, today: .init(showsContext: true, offline: store.connectionState != .connected,
                                       open: { showsDetails = true }))
            .sheet(isPresented: $showsDetails) {
                NavigationStack {
                    MessageDetailView(store: store, messageID: message.id)
                        .toolbar {
                            SheetCloseItem { showsDetails = false }
                        }
                }
            }
    }
}

/// Moves the open decision between Today's navigation stack (one column) and the detail column (two),
/// so a rotation or fold keeps it on screen.
private struct DecisionHandoff: ViewModifier {
    let isSplit: Bool
    @Binding var decisionID: MessageID?
    @Binding var showingDecision: Bool
    @Binding var columnDecision: MessageID?

    func body(content: Content) -> some View {
        content
            .onChange(of: isSplit) { _, split in
                if split {
                    columnDecision = showingDecision ? decisionID : nil
                    showingDecision = false
                } else if let columnDecision {
                    decisionID = columnDecision
                    showingDecision = true
                }
            }
            // Split, a card's open request lands in the column; the compact stack stays at its root.
            .onChange(of: showingDecision) { _, showing in
                guard isSplit, showing else { return }
                columnDecision = decisionID
                showingDecision = false
            }
    }
}

private struct SelectedDecisionKey: EnvironmentKey {
    static var defaultValue: MessageID? { nil }
}

extension EnvironmentValues {
    /// The decision open in the detail column; nil in one column, where the decision is pushed.
    var selectedDecision: MessageID? {
        get { self[SelectedDecisionKey.self] }
        set { self[SelectedDecisionKey.self] = newValue }
    }
}

extension View {
    func handsOffDecision(isSplit: Bool, decisionID: Binding<MessageID?>, showingDecision: Binding<Bool>,
                          columnDecision: Binding<MessageID?>) -> some View {
        modifier(DecisionHandoff(isSplit: isSplit, decisionID: decisionID, showingDecision: showingDecision,
                                 columnDecision: columnDecision))
    }
}
