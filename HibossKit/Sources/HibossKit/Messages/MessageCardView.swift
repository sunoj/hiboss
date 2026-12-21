// Draws a message's hiboss-card with the panel renderer, inside the message where the fence was,
// and the one-line notice for a card this app cannot draw. A card is a snapshot: no input, no actions.
// Exports MessageCardView and MessageCardNotice. Dependencies: SwiftUI, MessageCard, PanelRenderer, PanelStore.

import SwiftUI

public struct MessageCardView: View {
    private let card: MessageCard
    @StateObject private var store: PanelStore

    public init(_ card: MessageCard) {
        self.card = card
        _store = StateObject(wrappedValue: PanelStore(fixture: card.fixture))
    }

    public var body: some View {
        // Every figure draws its own hairline box, so the card adds no frame of its own.
        PanelRenderer(spec: card.spec, store: store, mode: .preview)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Selecting text inside charts and tables would fight their own gestures.
            .textSelection(.disabled)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("message-card")
    }
}

/// A card this app cannot draw: a newer catalog or a damaged body.
public struct MessageCardNotice: View {
    let label: String?

    public init(label: String?) { self.label = label }

    public var body: some View {
        Label {
            Text(verbatim: "\(label ?? kitL("Card")) · \(kitL("Needs a newer HiBoss"))")
        } icon: {
            Image(systemName: "rectangle.on.rectangle")
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.vertical, 8)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
        }
        .accessibilityIdentifier("message-card-notice")
    }
}
