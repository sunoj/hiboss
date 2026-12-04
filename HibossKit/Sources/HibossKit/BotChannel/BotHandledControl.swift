// The quiet "Handled" control on warning and critical rows, and what a row needs to offer it.
// Both states always reserve their space (hidden copies) and only one is live, so marking or undoing
// never moves the row or its neighbours. Exports BotRowHandling and internal BotHandledControl.
// Dependencies: SwiftUI, BotChannelPalette, kitL.

import SwiftUI

/// A row's handled state and its two actions; nil on rows that offer no Handled button.
public struct BotRowHandling {
    public let isHandled: Bool
    public let onMark: () -> Void
    public let onUndo: () -> Void

    public init(isHandled: Bool, onMark: @escaping () -> Void, onUndo: @escaping () -> Void) {
        self.isHandled = isHandled
        self.onMark = onMark
        self.onUndo = onUndo
    }
}

struct BotHandledControl: View {
    let handling: BotRowHandling
    let palette: BotChannelPalette

    var body: some View {
        // Hidden copies of both states reserve the larger size; only the live one is in the
        // accessibility tree and takes taps.
        ZStack(alignment: .trailing) {
            mark.hidden()
            handled.hidden()
            if handling.isHandled { handled } else { mark }
        }
        .fixedSize()
    }

    private var mark: some View {
        Button(action: handling.onMark) {
            Label(kitL("Handled"), systemImage: "checkmark")
        }
        .buttonStyle(BotQuietButtonStyle(fill: palette.chipFill, text: palette.secondary))
        .help(kitL("Mark this alert handled on all your devices"))
        .accessibilityLabel(kitL("Mark handled"))
        .accessibilityIdentifier("bot-mark-handled")
    }

    private var handled: some View {
        HStack(spacing: 6) {
            Label(kitL("Handled"), systemImage: "checkmark.circle")
                .font(.caption).foregroundStyle(palette.tertiary)
                .accessibilityIdentifier("bot-handled-caption")
            Button(kitL("Undo"), action: handling.onUndo)
                .buttonStyle(BotQuietButtonStyle(fill: .clear, text: palette.live))
                .accessibilityLabel(kitL("Undo handled"))
                .accessibilityIdentifier("bot-undo-handled")
        }
    }
}

/// A small caption-sized button: 28 pt visible; on iOS the tap target grows to 44 pt.
struct BotQuietButtonStyle: ButtonStyle {
    let fill: Color
    let text: Color

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .inlineControlLabel()
            .font(.caption.weight(.semibold))
            .foregroundStyle(text)
            .padding(.horizontal, 10)
            .frame(minHeight: 28)
            .background(fill, in: Capsule())
            .opacity(configuration.isPressed ? 0.6 : 1)
        #if os(iOS)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        #endif
    }
}
