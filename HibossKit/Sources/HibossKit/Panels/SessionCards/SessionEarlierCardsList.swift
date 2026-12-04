// "Earlier cards · this session": the session's finished cards, newest first, with a status
// glyph, title, outcome line and time; an unread result has a blue dot. The app hosts it in a
// popover (Mac) or a .medium sheet (iOS) and records seenTerminalVersion when a row opens.
// Exports: SessionEarlierCardsList, SessionEarlierRow. Dependencies: SwiftUI, SessionCardsModel.

import SwiftUI

/// One earlier card as a value, so the list renders without live tiles.
public struct SessionEarlierRow: Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let state: PanelTaskState
    /// "Completed · 10:20" or the result title.
    public let outcome: String
    public let hasUnreadResult: Bool
    /// A later attempt replaced this card: its glyph is neutral, whatever its state.
    public let isSuperseded: Bool

    public init(id: String, title: String, state: PanelTaskState, outcome: String, hasUnreadResult: Bool,
                isSuperseded: Bool = false) {
        self.id = id
        self.title = title
        self.state = state
        self.outcome = outcome
        self.hasUnreadResult = hasUnreadResult
        self.isSuperseded = isSuperseded
    }

    @MainActor
    public init(tile: PanelTile, freshness: PanelFreshnessPhrase, now: Date) {
        let stamp = freshness.text(at: now, lostReason: tile.lifecycle.lostReason)
        let result = tile.lifecycle.result?.title
        self.init(id: tile.id, title: tile.metadata?.title ?? tile.fixture.title, state: tile.lifecycle.taskState,
                  outcome: [result, stamp].compactMap { $0 }.joined(separator: " · "),
                  hasUnreadResult: tile.hasUnreadResult, isSuperseded: tile.isSuperseded)
    }
}

public struct SessionEarlierCardsList: View {
    let rows: [SessionEarlierRow]
    let palette: SessionCardPalette
    let onOpen: (String) -> Void

    public init(rows: [SessionEarlierRow], palette: SessionCardPalette, onOpen: @escaping (String) -> Void) {
        self.rows = rows
        self.palette = palette
        self.onOpen = onOpen
    }

    @MainActor
    public init(model: SessionCardsModel, palette: SessionCardPalette, onOpen: @escaping (String) -> Void) {
        let rows = model.earlierTiles.map { tile in
            SessionEarlierRow(tile: tile, freshness: model.freshness(for: tile), now: model.now(for: tile))
        }
        self.init(rows: rows, palette: palette, onOpen: onOpen)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(kitL("Earlier cards · this session")).font(.system(size: 13, weight: .semibold))
                .foregroundStyle(palette.ink).padding(.bottom, 8)
                .accessibilityAddTraits(.isHeader)
            if rows.isEmpty {
                Text(kitL("No earlier cards")).font(.system(size: 12)).foregroundStyle(palette.tertiary)
            }
            ForEach(rows) { row in
                Divider().overlay(palette.hairline)
                Button { onOpen(row.id) } label: { rowView(row) }.buttonStyle(.plain)
            }
        }
        .padding(12)
    }

    private func rowView(_ row: SessionEarlierRow) -> some View {
        HStack(spacing: 10) {
            Image(systemName: row.isSuperseded ? PanelFreshnessPhrase.supersededSymbol : glyph(row.state))
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(row.isSuperseded ? palette.tertiary : color(row.state)).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: row.title).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(palette.ink)
                Text(verbatim: row.outcome).font(.system(size: 11.5)).foregroundStyle(palette.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 4)
            if row.hasUnreadResult {
                Circle().fill(palette.live).frame(width: 8, height: 8)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: [row.title, row.outcome, row.hasUnreadResult ? kitL("Unread result") : nil]
            .compactMap { $0 }.joined(separator: ", ")))
        .accessibilityAddTraits(.isButton)
    }

    private func glyph(_ state: PanelTaskState) -> String {
        switch state {
        case .completed: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .lost: "exclamationmark.triangle.fill"
        case .cancelled, .running, .paused: "circle.slash"
        }
    }

    private func color(_ state: PanelTaskState) -> Color {
        switch state {
        case .completed: palette.settled
        case .failed: palette.critical
        case .lost: palette.signal
        case .cancelled, .running, .paused: palette.tertiary
        }
    }
}
