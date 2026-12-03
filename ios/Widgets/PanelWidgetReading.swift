// Builds a compact Home Screen reading from a matching panel definition and checkpoint.
// Uses the same normalized store and charts as the native session card.

import Foundation
import HibossKit

struct PanelWidgetReading: Sendable {
    let panelID: String
    let title: String
    let value: String?
    let label: String?
    let chart: PanelMiniChart?
    let published: Date?
    let observed: Date?
    let state: PanelTaskState

    @MainActor
    init(detail: PanelDetail, snapshot: PanelRelaySnapshot) throws {
        let metadata = detail.metadata
        guard snapshot.panelID == metadata.panelId, snapshot.protocolVersion == 2,
              snapshot.definitionRevision == detail.definition.definitionRevision,
              snapshot.definitionRevision == metadata.definitionRevision else { throw HibossAPIError.invalidResponse }
        let fixture = PanelFixture(remote: detail)
        let store = PanelStore(fixture: fixture)
        store.replaceTask(snapshot.task)
        panelID = metadata.panelId
        title = metadata.title
        published = panelDate(metadata.createdAt)
        observed = panelDate(snapshot.lastObservedAt)
        state = metadata.lifecycle.taskState
        if fixture.cardShape == .checklist {
            let list = ChecklistDigest(fixture: fixture, state: store.state)
            value = list.total == 0 ? nil : "\(list.done)/\(list.total)"
            label = nil
            chart = list.rows.isEmpty ? nil : .rows(list.rows)
        } else {
            let glance = PanelGlance(fixture: fixture, state: store.state)
            chart = glance.chart
            if case let .progress(fraction, measure) = chart {
                value = fraction.formatted(.percent.precision(.fractionLength(0)))
                label = measure
            } else if case let .measurement(number, measure, unit) = chart {
                value = [number.formatted(), unit].compactMap { $0 }.joined(separator: " ")
                label = measure
            } else if case .series = chart,
                      let series = PanelDashboardContent(fixture: fixture, state: store.state).series {
                value = series.values.reversed().lazy.compactMap { $0 }.first.map {
                    [$0.formatted(), series.unit].compactMap { $0 }.joined(separator: " ")
                }
                label = series.label
            } else {
                value = glance.headline
                label = glance.headlineLabel ?? glance.caption
            }
        }
    }

    var displayChart: PanelMiniChart? {
        if let chart { return chart }
        guard observed != nil || published != nil else { return nil }
        return .timeline(published: published, observed: observed)
    }

    static func load(id: String, api: any PanelsServing) async throws -> Self {
        let detail = try await api.fetchPanel(id)
        guard detail.metadata.panelId == id else { throw HibossAPIError.invalidResponse }
        return try await load(detail: detail, api: api)
    }

    private static func load(detail: PanelDetail, api: any PanelsServing) async throws -> Self {
        let id = detail.metadata.panelId
        let snapshot: PanelRelaySnapshot
        if let frozen = detail.metadata.finalSnapshot { snapshot = frozen }
        else { snapshot = try await api.fetchPanelState(id) }
        return try await Self(detail: detail, snapshot: snapshot)
    }
}

extension PanelWidgetReading {
    private static func eligible(_ metadata: PanelMetadata) -> Bool {
        metadata.lifecycle.taskState == .running && metadata.preference.placement != .archived
            && PanelWidgetLink.validID(metadata.id)
    }

    static func candidates(_ panels: [PanelMetadata]) -> [PanelMetadata] {
        panels.filter(eligible).map { panel in
            let observation = panelDate(panel.lifecycle.lastObservedAt)
            let created = panelDate(panel.createdAt) ?? .distantPast
            return (panel: panel, observed: observation ?? .distantPast, created: created)
        }.sorted { lhs, rhs in
            if lhs.observed != rhs.observed { return lhs.observed > rhs.observed }
            if lhs.created != rhs.created { return lhs.created > rhs.created }
            return lhs.panel.id < rhs.panel.id
        }.map(\.panel)
    }

    static func current(in panels: [PanelMetadata], api: any PanelsServing) async throws -> Self? {
        for candidate in candidates(panels) {
            try Task.checkCancellation()
            do {
                let detail = try await api.fetchPanel(candidate.id)
                guard detail.metadata.id == candidate.id else { throw HibossAPIError.invalidResponse }
                guard eligible(detail.metadata) else { continue }
                let reading = try await load(detail: detail, api: api)
                if reading.chart != nil { return reading }
            } catch HibossAPIError.requestFailed(let status, _) where [403, 404, 410].contains(status) {
                continue
            }
        }
        return nil
    }
}
