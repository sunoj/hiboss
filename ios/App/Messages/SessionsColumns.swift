// The Sessions tab: one pushing stack, or the session list beside the selected item's feed.
// Exports: SessionsColumns. The shell owns the path, so deep links and rotation keep the item.
// Dependencies: SwiftUI, HibossKit, ActivityView, TwoColumnSplit and the Sessions destinations.

import HibossKit
import SwiftUI

struct SessionsColumns: View {
    let inbox: InboxStore
    let connection: ConnectionStore
    let panels: PanelsModel
    let sessionAPI: (any SessionStreamServing)?
    let listWidth: CGFloat?
    @Binding var path: NavigationPath
    /// The first item in the path, highlighted in the list while two columns show.
    @State private var selected: AnyHashable?
    @State private var automaticSession: SessionRoute?
    @State private var sidebarPath = NavigationPath()
    @State private var historyFocus: HistorySelection?
    @State private var beforeHistory: NavigationPath?
    @State private var completedHistory = false
    @State private var search = ""
    @State private var showsAllIdle = false

    private var isSplit: Bool { listWidth != nil }

    var body: some View {
        TwoColumnSplit(listWidth: listWidth) {
            // History is a list-level destination. Item selections use the detail stack.
            NavigationStack(path: isSplit ? $sidebarPath : $path) {
                destinations(sessionList.listColumnIgnoresRail())
            }
            .environment(\.routeSelection, isSplit ? RouteSelection(selected: listSelection, select: select) : nil)
        } detail: {
            NavigationStack(path: $path) {
                destinations(automaticDetail)
            }
        }
        .onChange(of: isSplit) { _, split in
            if !split, path.isEmpty, let automaticSession,
               inbox.threadState(for: automaticSession.id).isEditing || inbox.threadAttachment?.sessionID == automaticSession.id {
                select(automaticSession)
            }
        }
        .onChange(of: sidebarPath.isEmpty) { _, empty in
            if empty, let beforeHistory {
                path = beforeHistory
                self.beforeHistory = nil
                historyFocus = nil
            }
        }
        .onChange(of: path.isEmpty) { _, empty in if empty { selected = nil } }
    }

    @ViewBuilder private var automaticDetail: some View {
        if let focus = historyFocus, !sidebarPath.isEmpty {
            historyDetail(focus)
        } else if let automaticSession {
            SessionMessagesView(route: automaticSession, api: sessionAPI, store: inbox, panels: panels,
                                showsConnectionIndicator: false)
                .id(automaticSession.id)
        } else {
            ContentUnavailableView("Select a session", systemImage: "bubble.left.and.bubble.right",
                                   description: Text("Its feed opens here."))
                .accessibilityIdentifier("sessions-detail-placeholder")
        }
    }

    private var listSelection: AnyHashable? {
        if !sidebarPath.isEmpty { return selected ?? historyFocus?.listValue }
        return selected ?? automaticSession.map(AnyHashable.init)
    }

    @ViewBuilder private func historyDetail(_ focus: HistorySelection) -> some View {
        switch focus {
        case let .conversation(route):
            SessionMessagesView(route: route, api: sessionAPI, store: inbox, panels: panels,
                                showsConnectionIndicator: false).id(route)
        case let .decision(id):
            MessageDetailView(store: inbox, messageID: id).id(id)
        case .empty(true):
            ContentUnavailableView("No handled decisions", systemImage: "checkmark.circle",
                                   description: Text("Handled decisions will appear here."))
        case .empty(false):
            ContentUnavailableView("No messages yet", systemImage: "bubble.left.and.bubble.right")
        }
    }

    private func showHistory(_ focus: HistorySelection, reset: Bool) {
        guard isSplit else { return }
        if beforeHistory == nil { beforeHistory = path }
        if reset {
            path = NavigationPath()
            selected = nil
        }
        if reset || path.isEmpty { historyFocus = focus }
    }

    private var sessionList: ActivityView {
        ActivityView(store: inbox, connection: connection, onFirstSession: selectFirst,
                     search: $search, showsAllIdle: $showsAllIdle)
    }

    private func selectFirst(_ route: SessionRoute) {
        guard isSplit, path.isEmpty else { return }
        automaticSession = route
    }

    private func select(_ value: any Hashable) {
        var next = NavigationPath()
        next.append(value)
        path = next
    }

    private func destinations(_ root: some View) -> some View {
        root
            .navigationDestination(for: MessageID.self) {
                // A swapped root value is a different message: never reuse the previous one's state.
                tracked(MessageDetailView(store: inbox, messageID: $0).id($0), value: $0)
            }
            .navigationDestination(for: SessionRoute.self) {
                tracked(SessionMessagesView(route: $0, api: sessionAPI, store: inbox, panels: panels,
                                            showsConnectionIndicator: !isSplit).id($0), value: $0)
            }
            .navigationDestination(for: ResolvedRoute.self) {
                tracked(ResolvedDecisionsView(store: inbox), value: $0)
            }
            .navigationDestination(for: HistoryRoute.self) { _ in
                SessionsHistoryView(store: inbox, completed: $completedHistory, showFirst: showHistory)
            }
    }

    /// The detail column's first screen has nothing to go back to, so it shows no back button.
    private func tracked(_ view: some View, value: some Hashable) -> some View {
        keepingTabs(view.navigationBarBackButtonHidden(isSplit && path.count <= 1))
            .onAppear { if path.count == 1 { selected = AnyHashable(value) } }
    }

    /// A push hides an iPad's tab bar; beside the list that would leave no way to other tabs.
    /// One column applies nothing: even `.automatic` here overrides a feed that hides the tabs.
    @ViewBuilder private func keepingTabs(_ view: some View) -> some View {
        if isSplit { view.toolbar(.visible, for: .tabBar) } else { view }
    }
}
