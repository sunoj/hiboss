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
    /// Ended and replaced by a later attempt of the same task (PanelAttempts); it is history, not news.
    public internal(set) var isSuperseded = false
    /// The attempt this one replaced ended as failed.
    public internal(set) var followsFailedAttempt = false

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
        guard lifecycle.taskState.isEnded, !isSuperseded else { return false }
        if lifecycle.taskState.requiresAcknowledgement { return needsAcknowledgement }
        return preference.seenTerminalVersion != metadata?.metadataVersion
    }

    public var needsAcknowledgement: Bool {
        !isSuperseded && lifecycle.taskState.requiresAcknowledgement && preference.acknowledgedTerminalVersion != metadata?.metadataVersion
    }

    /// The terminal status glyph: a superseded attempt is neutral, never an error.
    public var statusSymbol: String {
        isSuperseded ? PanelFreshnessPhrase.supersededSymbol : lifecycle.taskState.symbol
    }

    public var sourceLabel: String {
        if let producer { return producer.name }
        let who = agentName ?? agentID.map { kitL("agent \(String($0.prefix(8)))") } ?? kitL("Unattributed")
        guard let sessionLabel, !sessionLabel.isEmpty else { return who }
        return "\(who) · \(sessionLabel)"
    }
}
