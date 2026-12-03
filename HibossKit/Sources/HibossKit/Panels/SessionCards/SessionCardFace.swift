// One session card at a fixed height: header with the lifecycle pill, the attention row
// (an open question with Answer…, or Acknowledge), then the shape's body. The frame depends
// on shape, density and text size only; content is clipped to it, never the other way round.
// Exports: SessionCardFace. Dependencies: SwiftUI, SessionCardContent, the card bodies and palette.

import SwiftUI

public struct SessionCardFace: View {
    let content: SessionCardContent
    let density: SessionCardDensity
    let palette: SessionCardPalette
    let onAction: (SessionCardAction) -> Void
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    @Environment(\.colorSchemeContrast) private var contrast

    public init(content: SessionCardContent, density: SessionCardDensity, palette: SessionCardPalette,
                onAction: @escaping (SessionCardAction) -> Void) {
        self.content = content
        self.density = density
        self.palette = palette
        self.onAction = onAction
    }

    /// The card's frame height at a given text-size scale.
    public static func height(for shape: PanelCardShape, density: SessionCardDensity, scale: CGFloat = 1) -> CGFloat {
        SessionCardMetrics.height(for: shape, density: density) * scale
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: SessionCardMetrics.cornerRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            top
            SessionCardBody(digest: content.digest, density: density, attention: content.hasAttention,
                            palette: palette, scale: scale, fallback: content.fallbackChart, onAction: onAction)
                .padding(.horizontal, 12 * scale)
                .padding(.top, 6 * scale)
                .saturation(content.state == .lost ? 0 : content.state == .paused ? 0.3 : 1)
                .opacity(content.pill.tone == .stale ? 0.8 : 1)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .frame(height: Self.height(for: content.shape, density: density, scale: scale), alignment: .top)
        .background(palette.surface, in: shape)
        .clipShape(shape)
        .overlay { shape.strokeBorder(borderColor, lineWidth: content.needs != nil ? 1.5 : 1) }
        .contentShape(shape)
        .onTapGesture { onAction(.open) }
        .modifier(SessionCardInteraction(content: content, onAction: onAction))
    }

    private var borderColor: Color {
        if content.needs != nil { return palette.signal }
        return contrast == .increased ? palette.ink.opacity(0.6) : palette.hairline
    }

    private var top: some View {
        VStack(alignment: .leading, spacing: 2 * scale) {
            header
            if let needs = content.needs {
                needsRow(needs)
                if density == .column, let question = needs.question { questionLine(question, blocking: needs.blocking) }
            } else if content.needsAcknowledgement {
                acknowledgeRow
            }
        }
        .padding(.horizontal, 12 * scale)
        .padding(.top, 8 * scale)
        .padding(.bottom, content.needs != nil ? 6 * scale : 0)
        .background(content.needs != nil ? palette.signalSoft : .clear)
    }

    private var header: some View {
        HStack(spacing: 8 * scale) {
            Text(verbatim: content.title)
                .font(.system(size: 13 * scale, weight: .semibold))
                .foregroundStyle(palette.ink)
                .lineLimit(1)
            Spacer(minLength: 4 * scale)
            if content.hasUnreadResult {
                Circle().fill(palette.live).frame(width: 7 * scale, height: 7 * scale)
            }
            SessionCardPillView(pill: content.pill, palette: palette, scale: scale)
                .layoutPriority(density == .strip ? 0 : 1)
        }
        .frame(height: 20 * scale)
    }

    private func needsRow(_ needs: SessionCardNeeds) -> some View {
        HStack(spacing: 8 * scale) {
            Label(kitL("Needs your answer · \(needs.count)"), systemImage: "text.bubble.fill")
                .font(.system(size: 12 * scale, weight: .semibold))
                .foregroundStyle(palette.signal)
                .lineLimit(1)
            Spacer(minLength: 4 * scale)
            Button { onAction(.answer) } label: {
                Text(kitL("Answer…"))
                    .font(.system(size: 12 * scale, weight: .semibold))
                    .foregroundStyle(palette.onSignal)
                    .padding(.horizontal, 10 * scale)
                    .frame(height: 20 * scale)
                    .background(palette.signal, in: RoundedRectangle(cornerRadius: 6 * scale, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .frame(height: 24 * scale)
    }

    private func questionLine(_ question: String, blocking: Bool) -> some View {
        HStack(spacing: 6 * scale) {
            Text(verbatim: question).foregroundStyle(palette.ink).lineLimit(1)
            if blocking { Text(kitL("Blocks the task")).foregroundStyle(palette.tertiary).fixedSize() }
        }
        .font(.system(size: 12 * scale))
        .frame(height: 16 * scale)
    }

    private var acknowledgeRow: some View {
        HStack(spacing: 8 * scale) {
            Text(verbatim: content.outcome ?? "")
                .font(.system(size: 12 * scale))
                .foregroundStyle(palette.tertiary)
                .lineLimit(1)
            Spacer(minLength: 4 * scale)
            Button { onAction(.acknowledge) } label: {
                Text(kitL("Acknowledge"))
                    .font(.system(size: 12 * scale, weight: .semibold))
                    .foregroundStyle(palette.signal)
                    .padding(.horizontal, 10 * scale)
                    .frame(height: 20 * scale)
                    .overlay(RoundedRectangle(cornerRadius: 6 * scale, style: .continuous)
                        .strokeBorder(palette.signal, lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
        .frame(height: 24 * scale)
    }
}

/// VoiceOver: one element whose default action opens; Answer, Acknowledge and Show blocked items
/// are custom actions. Keyboard: Return opens, Option-Return answers.
private struct SessionCardInteraction: ViewModifier {
    let content: SessionCardContent
    let onAction: (SessionCardAction) -> Void

    func body(content view: Content) -> some View {
        view
            .focusable(interactions: .activate)
            .onKeyPress(keys: [.return]) { press in
                if press.modifiers.contains(.option), content.needs != nil { onAction(.answer) } else { onAction(.open) }
                return .handled
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: SessionCardAccessibility.label(for: content)))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onAction(.open) }
            .accessibilityActions {
                if content.needs != nil { Button(kitL("Answer")) { onAction(.answer) } }
                if content.needsAcknowledgement { Button(kitL("Acknowledge")) { onAction(.acknowledge) } }
                if case let .checklist(list) = content.digest, list.blocked > 0 {
                    Button(kitL("Show blocked items")) { onAction(.showBlocked) }
                }
            }
    }
}
