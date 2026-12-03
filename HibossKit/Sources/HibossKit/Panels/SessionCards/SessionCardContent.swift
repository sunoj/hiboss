// Everything one card face draws, as a value: title, digest, pill and what it asks of the boss.
// Building it from a tile is the only place a card reads live state, so faces stay pure.
// Exports: SessionCardContent, SessionCardAction and SessionCardAccessibility.
// Dependencies: PanelTile, SessionCardDigest, SessionCardPill, SessionCardNeeds.

import Foundation

/// What the boss did on a card. The app maps each one to navigation.
public enum SessionCardAction: String, CaseIterable, Sendable {
    /// Open the card detail.
    case open
    /// Open the detail scrolled to the done items (the checklist's "21 done" row).
    case openDone
    /// Open the detail scrolled to the form, focused on the first field.
    case answer
    /// Acknowledge a failed or lost card.
    case acknowledge
    /// Open the detail scrolled to the blocked items.
    case showBlocked
}

public struct SessionCardContent: Equatable, Sendable {
    public let id: String
    public let title: String
    public let digest: SessionCardDigest
    public let pill: SessionCardPill
    public let state: PanelTaskState
    public let needs: SessionCardNeeds?
    public let needsAcknowledgement: Bool
    public let hasUnreadResult: Bool
    /// The failure or loss explanation shown beside Acknowledge.
    public let outcome: String?
    let fallbackChart: PanelMiniChart?

    public init(id: String, title: String, digest: SessionCardDigest, pill: SessionCardPill,
                state: PanelTaskState, needs: SessionCardNeeds? = nil, needsAcknowledgement: Bool = false,
                hasUnreadResult: Bool = false, outcome: String? = nil, fallbackChart: PanelMiniChart? = nil) {
        self.id = id
        self.title = title
        self.digest = digest
        self.pill = pill
        self.state = state
        self.needs = needs
        self.needsAcknowledgement = needsAcknowledgement
        self.hasUnreadResult = hasUnreadResult
        self.outcome = outcome
        self.fallbackChart = fallbackChart
    }

    @MainActor
    public init(tile: PanelTile, needs: SessionCardNeeds?, freshness: PanelFreshnessPhrase, now: Date,
                timeline: PanelMiniChart? = nil) {
        let lifecycle = tile.lifecycle
        let digest = SessionCardDigest(fixture: tile.fixture, state: tile.store.state)
        let fallback: PanelMiniChart?
        switch digest {
        case .monitor, .series:
            let elements = PanelDashboardContent.orderedElements(in: tile.fixture.spec)
            fallback = PanelGlance.measurement(elements, state: tile.store.state) ?? timeline
        default:
            fallback = timeline
        }
        self.init(
            id: tile.id, title: tile.metadata?.title ?? tile.fixture.title,
            digest: digest,
            pill: SessionCardPill(phrase: freshness, lifecycle: lifecycle, now: now),
            state: lifecycle.taskState, needs: needs, needsAcknowledgement: tile.needsAcknowledgement,
            hasUnreadResult: tile.hasUnreadResult,
            outcome: lifecycle.result?.message ?? (lifecycle.taskState == .lost ? kitL("Ended without a result") : nil),
            fallbackChart: fallback)
    }

    public var shape: PanelCardShape { digest.shape }
    /// An open question or an acknowledgement takes the attention row under the header.
    public var hasAttention: Bool { needs != nil || needsAcknowledgement }
}

public enum SessionCardAccessibility {
    /// One spoken line per card, e.g. "Release checklist, Running, 21 of 31 done, 2 in progress,
    /// 3 blocked, Updated 12s ago".
    public static func label(for content: SessionCardContent) -> String {
        var parts = [content.title, content.state.title]
        if let needs = content.needs { parts.append(kitL("Needs your answer · \(needs.count)")) }
        parts.append(contentsOf: summary(content.digest))
        parts.append(content.pill.text)
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func summary(_ digest: SessionCardDigest) -> [String] {
        switch digest {
        case let .checklist(list):
            return [kitL("\(list.done) of \(list.total) done"), kitL("\(list.inProgress) in progress"),
                    kitL("\(list.blocked) blocked"), kitL("\(list.pending) pending")]
        case let .testSuite(suite):
            return [kitL("\(suite.passed) passed"), kitL("\(suite.failed) failed"), kitL("\(suite.running) running"),
                    kitL("\(suite.pending) pending"), kitL("of \(suite.total)")]
        case let .progress(progress):
            let percent = progress.fraction.map { $0.formatted(.percent.precision(.fractionLength(0))) }
            return [progress.label, percent ?? "—"] + progress.metrics.map { "\($0.label) \($0.text)" }
        case let .series(series):
            return ([series.headline] + series.secondary + [series.denominator]).compactMap { $0 }
                .map { "\($0.label) \($0.text)" }
        case let .monitor(monitor):
            return [monitor.stage].compactMap { $0 } + monitor.metrics.map { "\($0.label) \($0.text)" }
        case let .other(other):
            return [other.headline, other.headlineLabel, other.caption].compactMap { $0 }
        }
    }
}
