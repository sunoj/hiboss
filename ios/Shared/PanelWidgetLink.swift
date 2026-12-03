// Identifies the chart widget and routes a Home Screen tap to a single panel.
// Panel IDs are path segments in the authenticated panel API.

import Foundation

enum PanelWidgetLink {
    static let kind = "HiBossPanelChart"

    static let currentKind = "HiBossCurrentChart"

    static func validID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 160 && id.utf8.allSatisfy {
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }
    }

    static func url(for id: String) -> URL? {
        guard validID(id) else { return nil }
        var parts = URLComponents()
        parts.scheme = "hiboss"
        parts.host = "panel"
        parts.queryItems = [URLQueryItem(name: "id", value: id)]
        return parts.url
    }

    static func panelID(in url: URL) -> String? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.scheme == "hiboss", parts.host == "panel", parts.user == nil, parts.password == nil,
              parts.port == nil, parts.fragment == nil, parts.path.isEmpty,
              let items = parts.queryItems, items.count == 1, items[0].name == "id",
              let id = items[0].value, validID(id) else { return nil }
        return id
    }
}
