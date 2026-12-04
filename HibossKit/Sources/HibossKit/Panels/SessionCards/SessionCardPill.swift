// The lifecycle and freshness pill at the trailing end of a card header (design §4.1).
// The words come from PanelFreshnessPhrase (the host's clock), never from producer text,
// and every tone has its own glyph, so colour is never the only signal.
// Exports: SessionCardPill, SessionCardPillTone and SessionCardPillView. Dependencies: SwiftUI.

import SwiftUI

public enum SessionCardPillTone: String, Sendable {
    case live, stale, waiting, paused, lost, done, failed, cancelled

    public var symbol: String {
        switch self {
        case .live: "circle.fill"
        case .stale: "circle.dashed"
        case .waiting: "hourglass"
        case .paused: "pause.fill"
        case .lost: "exclamationmark.triangle.fill"
        case .done: "checkmark.circle.fill"
        case .failed: "xmark.circle.fill"
        case .cancelled: "circle.slash"
        }
    }
}

public struct SessionCardPill: Equatable, Sendable {
    public let text: String
    public let tone: SessionCardPillTone

    public init(text: String, tone: SessionCardPillTone) {
        self.text = text
        self.tone = tone
    }

    public init(phrase: PanelFreshnessPhrase, lifecycle: PanelLifecycle, now: Date) {
        tone = Self.tone(for: phrase)
        if tone == .failed, let reason = lifecycle.result?.title, !reason.isEmpty {
            text = kitL("Failed · \(reason)")
        } else {
            text = phrase.text(at: now, lostReason: lifecycle.lostReason)
        }
    }

    static func tone(for phrase: PanelFreshnessPhrase) -> SessionCardPillTone {
        switch phrase {
        case .updated: .live
        case .quiet, .asOf: .stale
        case .waitingForFirstUpdate: .waiting
        case .paused: .paused
        // A replaced attempt reads like a cancelled one: neutral glyph, secondary text.
        case .superseded: .cancelled
        case let .ended(state, _):
            switch state {
            case .lost: .lost
            case .failed: .failed
            case .cancelled: .cancelled
            case .completed: .done
            case .running: .live
            case .paused: .paused
            }
        }
    }
}

struct SessionCardPillView: View {
    let pill: SessionCardPill
    let palette: SessionCardPalette
    let scale: CGFloat

    var body: some View {
        HStack(spacing: 4 * scale) {
            Image(systemName: pill.tone.symbol)
                .font(.system(size: (pill.tone == .live ? 6 : 9) * scale, weight: .bold))
                .foregroundStyle(glyphColor)
            Text(verbatim: pill.text)
                .font(.system(size: 11 * scale))
                .foregroundStyle(textColor)
                .lineLimit(1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityHidden(true)
    }

    private var glyphColor: Color {
        switch pill.tone {
        case .live, .done: palette.settled
        case .lost: palette.signal
        case .failed: palette.critical
        case .stale, .waiting, .paused, .cancelled: palette.tertiary
        }
    }

    private var textColor: Color {
        switch pill.tone {
        case .done: palette.settled
        case .lost: palette.signal
        case .failed: palette.critical
        default: palette.secondary
        }
    }
}
