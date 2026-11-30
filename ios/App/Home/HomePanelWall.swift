// iOS dashboard wall with shared summary cards and native panel detail navigation.
// Exports: HomePanelWall and WatchingScreen, the wall pushed from Today's Watching summary.
// Exports HomePanelDetail for the selected panel, including notification routes.
// Dependencies: SwiftUI, HibossKit PanelsModel, PanelDashboardCard, and PanelRenderer.

import HibossKit
import SwiftUI

/// The full wall pushed from Today's Watching summary.
struct WatchingScreen: View {
    @ObservedObject var model: PanelsModel

    var initialSection: PanelWallSection = .now
    @State private var enteredWall = false

    var body: some View {
        ScrollView {
            HomePanelWall(model: model).padding(.vertical, Space.s)
        }
        .background(Theme.paper)
        .onAppear {
            if !enteredWall {
                model.section = initialSection
                enteredWall = true
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                NavigationLink {
                    ScrollView { HomePanelWall(model: model, archived: true).padding(.vertical, Space.s) }
                        .navigationTitle("Archived").navigationBarTitleDisplayMode(.inline)
                } label: { Label("Archived", systemImage: "archivebox") }
                .accessibilityIdentifier("watching-archived")
            }
            ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
        }
        .navigationTitle("Watching")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await model.load() }
    }
}

struct HomePanelWall: View {
    @ObservedObject var model: PanelsModel
    var archived = false
    @Environment(\.dynamicTypeSize) private var textSize

    private var tiles: [PanelTile] {
        archived ? model.tiles(in: .archived) : model.visibleTiles
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if model.isDemoMode {
                Text("Sample data").font(.hbCaption).foregroundStyle(Theme.ink2)
            }
            if !archived { PanelWallFilter(model: model, sections: [.now, .needsInput, .ended]) }
            if !tiles.isEmpty {
                wall
            } else if model.isLoading && !model.didLoadPanels {
                PendingStateView(title: String(localized: "Loading panels…"),
                                 onRetry: { await model.retryLoading() })
            } else {
                emptyState
            }
        }
        .padding(.horizontal, Space.m)
    }

    private var emptyState: some View {
        PanelWallEmptyState(model: model)
    }

    private var wall: some View {
        let columns = Array(repeating: GridItem(.flexible(), alignment: .top),
                            count: textSize.isAccessibilitySize ? 1 : 2)
        return LazyVGrid(columns: columns, alignment: .leading, spacing: Space.s) {
            ForEach(tiles) { tile in
                PanelDashboardCard(
                    tile: tile, freshness: displayedPanelFreshness(tile, model: model),
                    pendingCount: model.pendingCount(for: tile), clock: { model.serverNow(for: tile.id) }
                ) { model.open(tile.id) }
                    .contextMenu { PanelLifecycleMenu(tile: tile, model: model) }
                }
            }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct HomePanelDetail: View {
    let tile: PanelTile
    @ObservedObject var model: PanelsModel
    @ObservedObject private var store: PanelStore
    @Environment(\.openConnectionSettings) private var openSettings
    @State private var preferenceConfirmed = false

    init(tile: PanelTile, model: PanelsModel) {
        self.tile = tile
        self.model = model
        _store = ObservedObject(wrappedValue: tile.store)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(verbatim: tile.sourceLabel).font(.callout).foregroundStyle(Theme.ink2)
                PanelFreshnessLabel(freshness: displayedPanelFreshness(tile, model: model), lostReason: tile.lifecycle.lostReason,
                                    clock: { model.serverNow(for: tile.id) })
                    .font(.caption)
                PanelPendingNotice(freshness: displayedPanelFreshness(tile, model: model),
                                   retry: { await model.retryLoading() })
                PanelOutcomeView(tile: tile)
                PanelQuestionnairesView(tile: tile, panels: model)
                panelActions
                PanelRenderer(spec: tile.fixture.spec, store: store, webModel: model.webModel)
                    .disabled(tile.lifecycle.taskState != .running)
                if let answer = store.submittedAnswerText {
                    Text("Captured submission").font(.headline)
                    if store.submissionWasEdited {
                        Text("The form has changed since this submission.")
                            .font(.callout).foregroundStyle(Theme.ink2)
                    }
                    Text(verbatim: answer).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
            .padding(20)
        }
        .navigationTitle(Text(verbatim: tile.fixture.title))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let id = tile.metadata?.sessionId {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: SessionRoute(id: id, label: tile.sourceLabel)) {
                        Label("Open session", systemImage: "bubble.left.and.bubble.right")
                    }
                    .accessibilityIdentifier("panel-open-session")
                }
            }
            ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
        }
        .toolbarTitleMenu {
            PanelLifecycleMenu(tile: tile, model: model)
            Text(verbatim: tile.sourceLabel)
        }
        .toolbar(.visible, for: .tabBar)
    }

    private var panelActions: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu { PanelLifecycleMenu(tile: tile, model: model) } label: {
                HStack {
                    Text("Panel actions")
                    if model.pendingPreferenceIDs.contains(tile.id) { DelayedProgressView() }
                }.frame(minHeight: 44)
            }.disabled(model.pendingPreferenceIDs.contains(tile.id))
                .accessibilityLabel("Panel actions")
            if model.pendingPreferenceIDs.contains(tile.id) {
                PendingStateView(title: String(localized: "Updating panel…"), onSettings: openSettings)
            }
            if preferenceConfirmed { Text("Panel updated.").font(.hbCallout).foregroundStyle(Theme.ink2) }
            if let error = model.preferenceError {
                Label { Text(verbatim: error) } icon: { Image(systemName: "exclamationmark.triangle") }
                    .foregroundStyle(Theme.warn).font(.hbCallout)
            }
        }.onChange(of: model.pendingPreferenceIDs) { previous, current in
            if current.contains(tile.id) { preferenceConfirmed = false }
            else if previous.contains(tile.id) { preferenceConfirmed = model.preferenceError == nil }
        }
    }
}

struct PanelDetailRoute: Hashable {
    let id: String
}

struct HomePanelNavigation: ViewModifier {
    @ObservedObject var model: PanelsModel
    @Binding var path: NavigationPath
    let wide: Bool
    let active: Bool
    @State private var panelDepth: Int?

    func body(content: Content) -> some View {
        content
            .onChange(of: model.selectedTileID) { _, id in
                guard active, !wide else { return }
                if let depth = panelDepth, path.count >= depth {
                    panelDepth = nil
                    path.removeLast(path.count - depth + 1)
                }
                if let id { push(id) }
            }
            .onChange(of: path.count) { _, count in
                if let depth = panelDepth, count < depth {
                    panelDepth = nil
                    if !wide { model.closeDetail() }
                }
            }
            .onChange(of: wide) { _, wide in
                guard active else { return }
                if wide, let depth = panelDepth, path.count >= depth {
                    panelDepth = nil
                    path.removeLast(path.count - depth + 1)
                } else if !wide, let id = model.selectedTileID, panelDepth == nil {
                    push(id)
                }
            }
    }

    private func push(_ id: String) {
        path.append(PanelDetailRoute(id: id))
        panelDepth = path.count
    }
}
