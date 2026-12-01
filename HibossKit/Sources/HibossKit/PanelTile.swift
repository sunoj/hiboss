// Shared panel tile metadata and relay freshness presentation state.
// Exports: PanelTile and PanelFreshnessPhrase.
// Dependencies: PanelFixture, PanelStore, PanelDemoProducer, and SwiftUI Color.

import SwiftUI

@MainActor
public struct PanelTile: Identifiable {
    public var metadata: PanelMetadata?
    public var lifecycle: PanelLifecycle { metadata?.lifecycle ?? .running }
    public var preference: PanelPreference { metadata?.preference ?? .automatic }
    public let id: String
    public let fixture: PanelFixture
    public let store: PanelStore
    public let producer: PanelDemoProducer?
    public let agentID: String?
    public let agentName: String?
    public let sessionLabel: String?
    public let definitionRevision: Int?
    public let order: Int

    public init(
        id: String,
        fixture: PanelFixture,
        store: PanelStore,
        producer: PanelDemoProducer?,
        agentID: String?,
        agentName: String?,
        sessionLabel: String?,
        definitionRevision: Int?,
        order: Int,
        metadata: PanelMetadata? = nil
    ) {
        self.metadata = metadata
        self.id = id
        self.fixture = fixture
        self.store = store
        self.producer = producer
        self.agentID = agentID
        self.agentName = agentName
        self.sessionLabel = sessionLabel
        self.definitionRevision = definitionRevision
        self.order = order
    }

    var hasUnreadResult: Bool {
        guard lifecycle.taskState.isEnded else { return false }
        if lifecycle.taskState.requiresAcknowledgement { return needsAcknowledgement }
        return preference.seenTerminalVersion != metadata?.metadataVersion
    }

    public var needsAcknowledgement: Bool {
        lifecycle.taskState.requiresAcknowledgement && preference.acknowledgedTerminalVersion != metadata?.metadataVersion
    }

    public var sourceLabel: String {
        if let producer { return producer.name }
        let who = agentName ?? agentID.map { kitL("agent \(String($0.prefix(8)))") } ?? kitL("Unattributed")
        guard let sessionLabel, !sessionLabel.isEmpty else { return who }
        return "\(who) · \(sessionLabel)"
    }
}
