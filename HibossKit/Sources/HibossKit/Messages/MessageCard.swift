// A static display card carried in message Markdown as a hiboss-card fence
// (docs/live-panels/message-cards.md). The body is untrusted: anything but display
// components, or a catalog this app cannot draw, decodes to nil and shows a notice.
// Exports MessageCard. Dependencies: Foundation, PanelSpec, PanelValue and PanelFixture.

import Foundation

public struct MessageCard: Equatable, Sendable {
    public static let supportedCatalogVersions: ClosedRange<Int> = 1...4
    /// The display components a card may hold; inputs and actions belong to asks and panels.
    public static let displayTypes: Set<String> = [
        "Stack", "Grid", "Section", "Text", "Metric", "Progress", "Status", "Table", "LineChart", "BarChart",
        "Distribution", "Steps", "Timeline", "Image", "Tabs", "Compare",
    ]

    public let catalogVersion: Int
    public let spec: PanelSpec
    public let state: PanelValue

    public init?(body: String) {
        guard let data = body.data(using: .utf8),
              let raw = try? JSONDecoder().decode(Raw.self, from: data),
              Self.supportedCatalogVersions.contains(raw.catalogVersion),
              raw.spec.elements.count <= Self.maxElements,
              raw.spec.elements.values.allSatisfy({ Self.displayTypes.contains($0.type) && $0.on == nil }),
              Self.isTree(raw.spec)
        else { return nil }
        catalogVersion = raw.catalogVersion
        spec = raw.spec
        state = raw.state ?? .object([:])
    }

    /// The server's limits (panel-runtime spec.ts): the renderer recurses, so a body that skipped
    /// validation must not reach it with a cycle or an unbounded depth.
    static let maxElements = 200
    static let maxDepth = 12

    /// Every child exists, no element is its own ancestor, and no path is deeper than maxDepth.
    static func isTree(_ spec: PanelSpec) -> Bool {
        var done: Set<String> = []
        func visit(_ id: String, depth: Int, path: Set<String>) -> Bool {
            guard depth <= maxDepth, !path.contains(id), let element = spec.elements[id] else { return false }
            if done.contains(id) { return true }
            let inner = path.union([id])
            guard element.children.allSatisfy({ visit($0, depth: depth + 1, path: inner) }) else { return false }
            done.insert(id)
            return true
        }
        return visit(spec.root, depth: 1, path: [])
    }

    public var fixture: PanelFixture { PanelFixture(card: self) }

    /// The first label a reader would see in the card, walking the tree from its root.
    public static func label(_ body: String) -> String? {
        guard let data = body.data(using: .utf8),
              let raw = try? JSONDecoder().decode(LabelTree.self, from: data) else { return nil }
        var seen: Set<String> = []
        func visit(_ id: String) -> String? {
            guard seen.count <= 200, seen.insert(id).inserted, let element = raw.spec.elements[id] else { return nil }
            if let label = element.props?["label"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !label.isEmpty { return label }
            for child in element.children ?? [] { if let found = visit(child) { return found } }
            return nil
        }
        return visit(raw.spec.root)
    }

    private struct Raw: Decodable {
        let catalogVersion: Int
        let spec: PanelSpec
        let state: PanelValue?
    }

    private struct LabelTree: Decodable {
        struct Element: Decodable {
            let props: [String: PanelValue]?
            let children: [String]?
        }
        struct Spec: Decodable {
            let root: String
            let elements: [String: Element]
        }
        let spec: Spec
    }
}

extension PanelFixture {
    init(card: MessageCard) {
        self.init(name: "message-card", title: "", summary: nil, spec: card.spec, initialState: card.state)
    }
}
