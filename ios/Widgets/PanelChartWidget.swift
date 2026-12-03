// Configurable Home Screen chart. WidgetKit schedules authenticated checkpoint reads.
// The provider reads only the selected card and never advances its observation timestamp.

import HibossKit
import SwiftUI
import WidgetKit

struct PanelChartProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> PanelChartEntry { .init(date: .now, status: .preview) }

    func snapshot(for configuration: PanelWidgetIntent, in context: Context) async -> PanelChartEntry {
        if context.isPreview { return placeholder(in: context) }
        return await entry(configuration)
    }

    func timeline(for configuration: PanelWidgetIntent, in context: Context) async -> Timeline<PanelChartEntry> {
        let current = await entry(configuration)
        let interval: TimeInterval = current.reading?.state.isEnded == true ? 7_200 : 1_200
        return Timeline(entries: [current], policy: .after(.now.addingTimeInterval(interval)))
    }

    private func entry(_ configuration: PanelWidgetIntent) async -> PanelChartEntry {
        guard let choice = configuration.card else { return .init(date: .now) }
        guard let config = ShareConnection.read() else { return .init(date: .now, status: .connect) }
        guard let id = choice.panelID(for: config) else { return .init(date: .now, status: .choose) }
        do {
            let reading = try await PanelWidgetReading.load(id: id, api: HibossAPI(config: config))
            guard ShareConnection.read() == config else { return .init(date: .now, status: .connect) }
            return .init(date: .now, panelID: id, reading: reading)
        } catch HibossAPIError.requestFailed(status: 401, message: _) {
            return .init(date: .now, status: .connect)
        } catch HibossAPIError.requestFailed(let status, _) where [403, 404, 410].contains(status) {
            return .init(date: .now, status: .unavailable)
        } catch {
            return .init(date: .now, panelID: id, status: .retry)
        }
    }
}

struct PanelChartWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: PanelWidgetLink.kind, intent: PanelWidgetIntent.self,
                               provider: PanelChartProvider()) { entry in
            PanelChartWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.panelID.flatMap(PanelWidgetLink.url))
        }
        .configurationDisplayName("Live chart")
        .description("Follow a live card on your Home Screen.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct CurrentChartProvider: TimelineProvider {
    func placeholder(in context: Context) -> PanelChartEntry { .init(date: .now, status: .preview) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (PanelChartEntry) -> Void) {
        if context.isPreview { completion(placeholder(in: context)) }
        else { Task { completion(await currentEntry()) } }
    }

    func getTimeline(in context: Context,
                     completion: @escaping @Sendable (Timeline<PanelChartEntry>) -> Void) {
        Task {
            let entry = await currentEntry()
            completion(Timeline(entries: [entry], policy: .after(.now.addingTimeInterval(1_200))))
        }
    }

    private func currentEntry() async -> PanelChartEntry {
        guard let config = ShareConnection.read() else { return .init(date: .now, status: .connect) }
        do {
            let api = HibossAPI(config: config)
            let active = try await api.fetchPanels(activeOnly: true)
            let reading = try await PanelWidgetReading.current(in: active, api: api)
            guard ShareConnection.read() == config else { return .init(date: .now, status: .connect) }
            return .init(date: .now, panelID: reading?.panelID, reading: reading, status: .noCurrent)
        } catch HibossAPIError.requestFailed(status: 401, message: _) {
            return .init(date: .now, status: .connect)
        } catch {
            return .init(date: .now, status: .refreshFailed)
        }
    }
}

struct CurrentChartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: PanelWidgetLink.currentKind, provider: CurrentChartProvider()) { entry in
            PanelChartWidgetView(entry: entry, large: true)
                .containerBackground(.background, for: .widget)
                .widgetURL(entry.panelID.flatMap(PanelWidgetLink.url))
        }
        .configurationDisplayName("Current chart")
        .description("Automatically follows the most recently updated running chart.")
        .supportedFamilies([.systemLarge])
    }
}
