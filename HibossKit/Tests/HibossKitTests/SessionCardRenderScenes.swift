// Scenes for the session-card render evidence: a four-card session (so the column shows three
// cards and the "+1 more" row), the strip band, and window-like composites of the wide (right
// column) and narrow (strip) layouts with placeholder conversation. Synthetic data only.
// Exports: SessionCardRenderScenes. Dependencies: SwiftUI, HibossKit, SessionCardFixtures.

import SwiftUI
@testable import HibossKit

@MainActor
enum SessionCardRenderScenes {
    private typealias Fx = SessionCardFixtures

    static func contents() throws -> [SessionCardContent] {
        let monitor = try Fx.catalog("service-monitor.json")
        let progress = try Fx.catalog("download-progress.json")
        return [
            Fx.content(try Fx.catalog("todo.json"), state: SessionCardRenderTests.releaseChecklist),
            Fx.content(try Fx.catalog("e2e-test-run.json"), state: Fx.tests(passed: 18, failed: 1, running: 3, pending: 6),
                       needs: Fx.needs),
            Fx.content(monitor, state: monitor.initialState),
            Fx.content(progress, state: progress.initialState, pill: SessionCardPill(text: "Updated 3s ago", tone: .live)),
        ]
    }

    static func set(_ cards: [SessionCardContent]) -> SessionCardSet {
        SessionCardSet(
            live: cards.map { SessionCardSlot(id: $0.id, state: $0.state, pendingCount: $0.needs?.count ?? 0,
                                              needsAcknowledgement: $0.needsAcknowledgement) },
            earlier: earlierRows.map { SessionEarlierCard(id: $0.id, state: $0.state, endedAt: nil,
                                                          hasUnreadResult: $0.hasUnreadResult) })
    }

    static let earlierRows = [
        SessionEarlierRow(id: "e1", title: "Image pipeline benchmark", state: .completed,
                          outcome: "Completed · 10:20", hasUnreadResult: true),
        SessionEarlierRow(id: "e2", title: "Lint and format", state: .failed, outcome: "3 files · Failed · 09:58",
                          hasUnreadResult: false),
        SessionEarlierRow(id: "e3", title: "Asset compression", state: .cancelled, outcome: "Cancelled · 09:31",
                          hasUnreadResult: false),
    ]

    static func stripPage<Card: View>(set: SessionCardSet, palette: SessionCardPalette,
                                      card: @escaping (SessionCardSlot) -> Card) -> some View {
        SessionCardStripContainer(cards: set, palette: palette, cardsPerPage: 2, onEarlier: {}, onSummary: {}, card: card)
            .padding(.vertical, 8)
            .background(palette.surface.opacity(0.0))
    }

    /// Wide window (thread + 400 pt right column) above a narrow 640 pt window with the strip.
    static func window<Column: View, Card: View>(set: SessionCardSet, palette: SessionCardPalette, column: Column,
                                                 card: @escaping (SessionCardSlot) -> Card) -> some View {
        VStack(spacing: 24) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) { titleBar(palette); conversation(palette) }
                VStack(alignment: .leading, spacing: 22) {
                    column
                    details(palette)
                }
                .padding(.horizontal, 20).padding(.vertical, 18)
                .frame(width: 400, alignment: .top)
                .background(palette.surface)
            }
            .frame(height: 980, alignment: .top)
            .clipped()
            VStack(spacing: 0) {
                titleBar(palette)
                // ImageRenderer cannot draw a ScrollView, so the narrow scene uses the page that fits.
                stripPage(set: SessionCardSet(live: Array(set.live.prefix(2)), earlier: set.earlier), palette: palette,
                          card: card)
                Divider()
                conversation(palette)
            }
            .frame(width: 640, height: 520, alignment: .top)
            .clipped()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private static func titleBar(_ palette: SessionCardPalette) -> some View {
        HStack {
            Text(verbatim: "Release 1.4 · 0x5EED").font(.system(size: 15, weight: .semibold)).foregroundStyle(palette.ink)
            Spacer()
            Text(verbatim: "Running").font(.system(size: 12)).foregroundStyle(palette.settled)
        }
        .padding(.horizontal, 20).frame(height: 52)
    }

    private static func conversation(_ palette: SessionCardPalette) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(0..<8, id: \.self) { index in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Agent 0x5EED · 10:\(10 + index)").font(.system(size: 11)).foregroundStyle(palette.tertiary)
                    Text(verbatim: "Synthetic message \(index): working through the release steps and reporting back.")
                        .font(.system(size: 13)).foregroundStyle(palette.ink)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28).padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private static func details(_ palette: SessionCardPalette) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: "Session details").font(.system(size: 14, weight: .semibold)).foregroundStyle(palette.ink)
            Text(verbatim: "Project  hiboss-demo-0x5EED").font(.system(size: 12)).foregroundStyle(palette.secondary)
            Text(verbatim: "Agent    builder-0x5EED").font(.system(size: 12)).foregroundStyle(palette.secondary)
        }
    }
}
