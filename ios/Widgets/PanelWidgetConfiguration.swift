// Provides the Home Screen card picker from the current account's panel list.
// Widget selections remain scoped to the connection that supplied the card.

import AppIntents
import CryptoKit
import Foundation
import HibossKit
import WidgetKit

struct WidgetPanelChoice: AppEntity {
    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Live card")
    static let defaultQuery = WidgetPanelQuery()
    let id: String
    let title: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }

    static func prefix(for config: ConnectionConfig) -> String {
        let data = Data(SessionReadAccount(config: config).storageKey.utf8)
        return Data(SHA256.hash(data: data).prefix(16)).base64EncodedString() + ":"
    }

    func panelID(for config: ConnectionConfig) -> String? {
        let prefix = Self.prefix(for: config)
        guard id.hasPrefix(prefix) else { return nil }
        let panelID = String(id.dropFirst(prefix.count))
        return PanelWidgetLink.validID(panelID) ? panelID : nil
    }
}

struct WidgetPanelQuery: EntityQuery {
    func suggestedEntities() async throws -> [WidgetPanelChoice] {
        guard let config = ShareConnection.read() else { return [] }
        let panels = try await HibossAPI(config: config).fetchPanels()
        guard ShareConnection.read() == config else { return [] }
        let prefix = WidgetPanelChoice.prefix(for: config)
        return panels.filter { $0.preference.placement != .archived && PanelWidgetLink.validID($0.id) }
            .map { WidgetPanelChoice(id: prefix + $0.id, title: $0.title) }
    }

    func entities(for identifiers: [String]) async throws -> [WidgetPanelChoice] {
        // Keep an explicit selection through a transient failure; the provider authorizes each read.
        let config = ShareConnection.read()
        var result: [WidgetPanelChoice] = []
        for id in identifiers {
            let choice = WidgetPanelChoice(id: id, title: String(localized: "Live card"))
            if let config, let panel = choice.panelID(for: config),
               let detail = try? await HibossAPI(config: config).fetchPanel(panel),
               ShareConnection.read() == config {
                result.append(WidgetPanelChoice(id: id, title: detail.metadata.title))
            } else {
                result.append(choice)
            }
        }
        return result
    }
}

struct PanelWidgetIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Live chart"
    @Parameter(title: "Live card") var card: WidgetPanelChoice?
}
