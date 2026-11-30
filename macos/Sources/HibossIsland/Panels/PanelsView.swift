// Embeddable Panels section and detail for the unified macOS dashboard.
// Exports: DashboardPanelsSection, MacPanelWall, and DashboardPanelDetail.
// Dependencies: SwiftUI and HibossKit panel models, rendering, and lifecycle controls.

import SwiftUI
import HibossKit

struct DashboardPanelsSection: View {
    @ObservedObject var model: PanelsModel
    var sessionID: String? = nil
    private var tiles: [PanelTile] { MacPanelWall.scopedTiles(model.visibleTiles, sessionID: sessionID) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L("Live tasks")).font(.title2.bold())
                Text(verbatim: !model.didLoadPanels
                    ? "—" : tiles.count.formatted())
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
            if !tiles.isEmpty {
                MacPanelWall(model: model, sessionID: sessionID)
            } else if model.didLoadPanels || (!model.isLoading && model.failureMessage == nil) {
                if sessionID != nil {
                    Text(L("No panels in this session.")).foregroundStyle(TodayStyle.secondary)
                } else {
                    PanelWallEmptyState(model: model).frame(minHeight: 180)
                }
            }
        }
        .accessibilityIdentifier("dashboard.panels")
    }
}

struct MacPanelWall: View {
    @ObservedObject var model: PanelsModel
    var sessionID: String? = nil

    @State private var isKey = false

    static func scopedTiles(_ tiles: [PanelTile], sessionID: String?) -> [PanelTile] {
        guard let sessionID else { return tiles }
        return tiles.filter { $0.metadata?.sessionId == sessionID }
    }

    var body: some View {
        PanelWallLayout {
            ForEach(Self.scopedTiles(model.visibleTiles, sessionID: sessionID)) { tile in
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
    let tile: PanelTile
    @ObservedObject var model: PanelsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Button(L("Close panel"), systemImage: "xmark") { model.closeDetail() }
                Spacer()
                PanelFreshnessLabel(freshness: model.freshness(for: tile), lostReason: tile.lifecycle.lostReason,
                                    clock: { model.serverNow(for: tile.id) })
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(tile.fixture.title).font(.title.bold())
                Text(tile.sourceLabel).font(.callout).foregroundStyle(TodayStyle.secondary)
            }
            PanelOutcomeView(tile: tile)
            PanelQuestionnairesView(tile: tile, panels: model)
            Menu(L("Panel actions")) { PanelLifecycleMenu(tile: tile, model: model) }
            PanelRenderer(spec: tile.fixture.spec, store: tile.store, webModel: model.webModel)
                        .disabled(tile.lifecycle.taskState != .running)
                .frame(maxWidth: .infinity, alignment: .leading)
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
