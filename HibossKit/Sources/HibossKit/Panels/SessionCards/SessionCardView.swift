// A live session card for one tile: observes the tile's store and re-reads the freshness
// every second while the surface is visible, then draws a SessionCardFace.
// Exports: SessionCardView. Dependencies: SwiftUI, PanelTile, SessionCardsModel, SessionCardFace.

import SwiftUI

public struct SessionCardView: View {
    let tile: PanelTile
    @ObservedObject private var store: PanelStore
    @ObservedObject private var model: SessionCardsModel
    let density: SessionCardDensity
    let palette: SessionCardPalette
    let onAction: (SessionCardAction) -> Void
    @Environment(\.surfaceIsVisible) private var isVisible

    public init(tile: PanelTile, model: SessionCardsModel, density: SessionCardDensity, palette: SessionCardPalette,
                onAction: @escaping (SessionCardAction) -> Void) {
        self.tile = tile
        _store = ObservedObject(wrappedValue: tile.store)
        _model = ObservedObject(wrappedValue: model)
        self.density = density
        self.palette = palette
        self.onAction = onAction
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 1).paused(!isVisible)) { _ in
            SessionCardFace(
                content: SessionCardContent(tile: tile, needs: model.needs(for: tile),
                                            freshness: model.freshness(for: tile), now: model.now(for: tile),
                                            timeline: model.panels.observationTimeline(for: tile)),
                density: density, palette: palette, onAction: onAction)
        }
    }
}
