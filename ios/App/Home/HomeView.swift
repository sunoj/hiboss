// Home tab shell: refresh, loading, navigation around HomeContent.
// Exports: HomeView. It does not observe the stores: a store change re-ran this body, and the
// new refresh action it created invalidated every view under Home (see HomeContent).

import HibossKit
import SwiftUI
import UIKit

// Message rows push MessageID onto the Home tab's own NavigationStack.
struct HomeView: View {
    let inbox: InboxStore
    let sessionAPI: (any SessionStreamServing)?
    let panels: PanelsModel
    @Environment(\.openConnectionSettings) private var openSettings
    @Environment(\.scenePhase) private var scenePhase
    /// The shell owns the selection, so it survives a switch between one and two columns.
    @Binding var decisionID: MessageID?
    /// The decision pushed in one column. It is not the deck's card, which advances once answered.
    @Binding var openedDecision: MessageID?
    /// Two columns show the decision beside the cards.
    let showsDecisionInline: Bool
    @Binding var watchingVisible: Bool
    @State private var drawsRail = false
    @State private var actionNote: String?
    @Binding var resultRoute: TodayResultRoute?
    @State private var detailSession: SessionRoute?

    var body: some View {
        HomeContent(inbox: inbox, panels: panels, actionNote: $actionNote, decisionID: $decisionID,
                    openedDecision: $openedDecision, resultRoute: $resultRoute, isSplit: showsDecisionInline)
            .accessibilityHidden(pushedDecision.wrappedValue != nil)
            .background(Theme.paper)
            .measuresSideRail($drawsRail)
            .navigationTitle(showsDecisionInline ? Text(verbatim: "") : Text("Today"))
            .toolbarTitleDisplayMode(showsDecisionInline ? .inline : .inlineLarge)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    TodayConnectionGlyph(inbox: inbox, onRail: drawsRail, openSettings: openSettings)
                    settingsButton
                }
            }
            .refreshable {
                Task {
                    async let messages: Void = inbox.refresh()
                    async let wall: Void = panels.load()
                    _ = await (messages, wall)
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    Task { await panels.load() }
                }
            }
            .navigationDestination(for: MessageID.self) { MessageDetailView(store: inbox, messageID: $0) }
            .navigationDestination(for: WatchingRoute.self) { route in
                WatchingScreen(model: panels, initialSection: route.section)
                    .onAppear { watchingVisible = true }
                    .onDisappear { watchingVisible = false }
            }
            .navigationDestination(for: PanelDetailRoute.self) { route in
                if let tile = panels.tiles.first(where: { $0.id == route.id }) {
                    HomePanelDetail(tile: tile, model: panels)
                }
            }
            .navigationDestination(for: SessionRoute.self) {
                SessionMessagesView(route: $0, api: sessionAPI, store: inbox, panels: panels)
            }
            .navigationDestination(item: compactResult) { route in
                if case .message(let id) = route {
                    openedMessage(id)
                } else {
                    route.destination(inbox: inbox, panels: panels, api: sessionAPI, inline: false)
                }
            }
            .navigationDestination(item: pushedDecision) { id in
                openedMessage(id, fromToday: true)
            }
            .closesOnRouteTakeover {
                resultRoute = nil
                detailSession = nil
                openedDecision = nil
            }
            .alert(
                "Heads up",
                isPresented: Binding(get: { actionNote != nil }, set: { if !$0 { actionNote = nil } }),
                presenting: actionNote
            ) { _ in
                Button("OK", role: .cancel) {}
            } message: { note in
                Text(verbatim: note)
            }
    }

    /// A message pushed by an item destination pushes its session the same way. A value link here
    /// would append to the stack's path, which rebuilds this screen instead of showing the session.
    private func openedMessage(_ id: MessageID, fromToday: Bool = false) -> some View {
        MessageDetailView(store: inbox, messageID: id, fromToday: fromToday,
                          openSession: { detailSession = $0 })
            .navigationDestination(item: $detailSession) { route in
                SessionMessagesView(route: route, api: sessionAPI, store: inbox, panels: panels)
            }
            .toolbar(.visible, for: .tabBar)
    }

    private var compactResult: Binding<TodayResultRoute?> {
        Binding(get: { showsDecisionInline ? nil : resultRoute }, set: {
            if !showsDecisionInline { resultRoute = $0 }
        })
    }

    private var settingsButton: some View {
        Group {
            if drawsRail {
                Button { openSettings() } label: { Image(systemName: "person.crop.circle.fill") }
            } else {
                Button { openSettings() } label: {
                    Image(systemName: "person.crop.circle.fill")
                        .frame(minWidth: 44, minHeight: 45)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityLabel("Settings")
        .accessibilityIdentifier("today-settings")
    }

    private var pushedDecision: Binding<MessageID?> {
        Binding(get: { showsDecisionInline ? nil : openedDecision }, set: { openedDecision = $0 })
    }
}
