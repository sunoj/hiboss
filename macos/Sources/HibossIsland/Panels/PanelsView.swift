// Embeddable Panels section and detail for the unified macOS dashboard.
// Exports: DashboardPanelsSection, MacPanelWall, and DashboardPanelDetail.
// Dependencies: SwiftUI and HibossKit panel models, rendering, and lifecycle controls.

import SwiftUI
import HibossKit

struct DashboardPanelsSection: View {
    @ObservedObject var model: PanelsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L("Live tasks")).font(.title2.bold())
                Text(verbatim: !model.didLoadPanels
                    ? "—" : model.visibleTiles.count.formatted())
                    .foregroundStyle(TodayStyle.secondary).monospacedDigit()
                Spacer()
                CachedReadStatus(isRefreshing: model.isRefreshing, failure: model.failureMessage,
                    retry: { Task { await model.load() } })
            }
            PanelWallFilter(model: model)
            if model.isDemoMode {
                Label(L("Sample data · Local preview"), systemImage: "info.circle")
                    .font(.callout).foregroundStyle(TodayStyle.secondary)
            }
            if let failure = model.failureMessage, !model.didLoadPanels {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(TodayStyle.signal)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L("Retry panels")) { Task { await model.load() } }
            }
            if !model.visibleTiles.isEmpty {
                MacPanelWall(model: model)
            } else if model.didLoadPanels || (!model.isLoading && model.failureMessage == nil) {
                PanelWallEmptyState(model: model).frame(minHeight: 180)
            }
        }
        .accessibilityIdentifier("dashboard.panels")
    }
}

/// The Watching wall only; a session shows its own cards (Sessions/Cards), never the wall.
struct MacPanelWall: View {
    @ObservedObject var model: PanelsModel

    @State private var isKey = false

    var body: some View {
        PanelWallLayout {
            ForEach(model.visibleTiles) { tile in
                VStack(alignment: .leading) {
                    PanelDashboardCard(tile: tile, freshness: model.freshness(for: tile),
                    pendingCount: model.pendingCount(for: tile), clock: { model.serverNow(for: tile.id) }) { model.open(tile.id) }
                    .background(TodayStyle.surface, in: RoundedRectangle(cornerRadius: 24))
                    .modifier(PanelWallSeen(tile: tile, model: model, isKey: isKey))
                    .contextMenu { PanelLifecycleMenu(tile: tile, model: model) }
                    if tile.needsAcknowledgement {
                        Button(L("Acknowledge")) { Task { await model.setPreference(tile, acknowledge: true) } }
                    }
                }
                    .layoutValue(key: PanelTileSizeLayoutValueKey.self, value: tile.fixture.spec.tileSize)
                }
            }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SessionWindowKeyReader(isKey: $isKey))
    }
}

struct DashboardPanelDetail: View {
    /// Scroll targets inside the detail, for a host wrapped in a ScrollViewReader.
    enum Anchor: String { case questions, content }

    let tile: PanelTile
    @ObservedObject var model: PanelsModel
    /// Closes a host-owned presentation (the session's card sheet); nil closes the wall detail.
    var onClose: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button(L("Close panel"), systemImage: "xmark") {
                    if let onClose { onClose() } else { model.closeDetail() }
                }
                Spacer()
                PanelFreshnessLabel(freshness: model.freshness(for: tile), lostReason: tile.lifecycle.lostReason,
                                    clock: { model.serverNow(for: tile.id) })
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(tile.fixture.title).font(.title.bold())
                Text(tile.sourceLabel).font(.callout).foregroundStyle(TodayStyle.secondary)
            }
            PanelOutcomeView(tile: tile)
            PanelQuestionnairesView(tile: tile, panels: model).id(Anchor.questions)
            Menu(L("Panel actions")) { PanelLifecycleMenu(tile: tile, model: model) }
            PanelRenderer(spec: tile.fixture.spec, store: tile.store, webModel: model.webModel)
                .disabled(tile.lifecycle.taskState != .running)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(Anchor.content)
            if let answer = tile.store.submittedAnswerText {
                Text(L("Captured submission")).font(.headline).padding(.top, 10)
                if tile.store.submissionWasEdited {
                    Text(L(
                        "Form edited since submission; this is the previous answer, not the current draft."))
                        .font(.callout).foregroundStyle(TodayStyle.secondary)
                }
                Text(answer).font(.body.monospaced()).textSelection(.enabled)
                    .foregroundStyle(TodayStyle.secondary)
            }
        }
    }
}
