// Shows durable questionnaires inside the shared panel detail experience.
// Exports PanelQuestionnairesView for iOS and macOS, with explicit draft restart/recovery.
// Dependencies: SwiftUI, PanelsModel, native PanelRenderer, and questionnaire models.

import SwiftUI

public struct PanelQuestionnairesView: View {
    let tile: PanelTile
    @ObservedObject var panels: PanelsModel

    public init(tile: PanelTile, panels: PanelsModel) { self.tile = tile; self.panels = panels }

    public var body: some View {
        if panels.tiles.contains(where: { $0.id == tile.id }) {
            PanelQuestionnairesContent(tile: tile, panels: panels).id(panels.identityGeneration)
        }
    }
}

private struct PanelQuestionnairesContent: View {
    let tile: PanelTile
    @ObservedObject var panels: PanelsModel
    @State private var records: [QuestionnaireRecord] = []
    @State private var service: (any QuestionnaireServing)?
    @State private var answerer: BossIdentity?
    @State private var error: String?
    @State private var isRefreshing = false
    @State private var hasLoaded = false
    @State private var refreshGeneration = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            #if os(iOS)
            // Only the first load of expected questions holds a row; later reloads stay silent.
            NativeRefreshStatus(isRefreshing: !panels.isDemoMode && isRefreshing,
                                error: error, title: kitL("Loading questions…"),
                                reservesRow: !hasLoaded && panels.pendingCount(for: tile) > 0, retry: retry)
            #else
            if !hasLoaded && isRefreshing { ProgressView(kitL("Loading questions…")) }
            if let error {
                Text(verbatim: error).foregroundStyle(.secondary).font(.callout)
                Button(kitL("Retry questions")) { Task { await refresh() } }.disabled(isRefreshing)
            }
            #endif
            if let service, let answerer, let bossID = tile.metadata?.targetBossId {
                ForEach(records) { record in
                    QuestionnaireEditor(
                        record: record, bossID: bossID, answerer: answerer, service: service,
                        currentTime: { panels.serverNow(for: tile.id) }) {
                            await panels.refreshPendingQuestionnaires()
                        }
                        .id("\(service.questionnaireScope)/\(bossID)/\(record.id)")
                }
            }
        }
        .task(id: tile.id) {
            guard !panels.isDemoMode else { return }
            while !Task.isCancelled {
                await refresh()
                do { try await Task.sleep(for: .seconds(10)) } catch { return }
            }
        }
    }

    private func refresh(replacing: Bool = false) async {
        guard !isRefreshing || replacing else { return }
        refreshGeneration += 1
        let generation = refreshGeneration
        isRefreshing = true
        defer { if generation == refreshGeneration { isRefreshing = false } }
        do {
            let api = try await panels.questionnaireService()
            let fetched = try await api.fetchQuestionnaires(panelID: tile.id)
            let boss = if let answerer { answerer } else { try await api.fetchBossIdentity() }
            try Task.checkCancellation()
            guard generation == refreshGeneration else { return }
            records = fetched.sorted { $0.isOpen(at: panels.now) && !$1.isOpen(at: panels.now) }
            answerer = boss
            service = api
            error = nil
            hasLoaded = true
        } catch is CancellationError { return }
        catch {
            guard generation == refreshGeneration else { return }
            if AccountAuthorization.shared.reject(error) { return }
            self.error = error.localizedDescription
        }
    }

    #if os(iOS)
    private func retry() async {
        await refresh(replacing: true)
    }
    #endif
}
