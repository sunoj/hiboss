// Routes Today selections between the list and the detail as the window changes width.
// The shell owns the notification path and the result replaced by an incoming panel.

import HibossKit
import SwiftUI

struct TodayColumns: View {
    let inbox: InboxStore
    @ObservedObject var panels: PanelsModel
    let sessionStreamAPI: (any SessionStreamServing)?
    let listWidth: CGFloat?
    let defaultDecision: MessageID?
    let active: Bool
    let openingPanel: Bool
    let openPendingPanel: () async -> Void
    @Binding var homePath: NavigationPath
    @Binding var todayResult: TodayResultRoute?
    @State private var watchingVisible = false
    @State private var decisionID: MessageID?
    @State private var showingDecision = false
    @State private var columnDecision: MessageID?

    var body: some View {
        let selected = columnDecision ?? defaultDecision
        return TwoColumnSplit(listWidth: listWidth) {
            NavigationStack(path: $homePath) {
                HomeView(
                    inbox: inbox,
                    sessionAPI: sessionStreamAPI,
                    panels: panels,
                    decisionID: $decisionID,
                    showingDecision: $showingDecision,
                    showsDecisionInline: listWidth != nil, watchingVisible: $watchingVisible,
                    resultRoute: $todayResult
                )
                .hbReadableWidth()
                .listColumnIgnoresRail()
                .safeAreaInset(edge: .bottom) {
                    if openingPanel {
                        PendingStateView(title: String(localized: "Opening panel…"),
                                         onRetry: { await openPendingPanel() })
                            .padding(12).background(.bar)
                    }
                }
            }
            .environment(\.selectedDecision, listWidth != nil && todayResult == nil ? selected : nil)
        } detail: {
            TodayDecisionColumn(inbox: inbox, decisionID: selected, sessionAPI: sessionStreamAPI,
                                panels: panels, watchingVisible: watchingVisible, resultRoute: todayResult)
        }
        .modifier(HomePanelNavigation(model: panels, path: $homePath, wide: listWidth != nil,
                                      active: active))
        .onChange(of: todayResult) { _, result in
            if result != nil { columnDecision = nil }
        }
        .onChange(of: panels.selectedTileID) { _, id in
            if id != nil { todayResult = nil }
        }
        .handsOffDecision(isSplit: listWidth != nil, decisionID: $decisionID,
                          showingDecision: $showingDecision, columnDecision: $columnDecision)
    }
}
