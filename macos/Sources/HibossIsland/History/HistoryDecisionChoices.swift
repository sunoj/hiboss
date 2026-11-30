// The message sheet's choices as full-width, tall buttons: the first in the accent colour, the
// rest bordered, numbered for ⌘1…⌘9, the default bound to Return. Image choices keep the
// picture layout of DecisionChoices.
// Exports: HistoryDecisionChoices. Dependencies: SwiftUI, HibossKit, DecisionChoices.

import HibossKit
import SwiftUI

struct HistoryDecisionChoices: View {
    let item: AttentionItem
    let isSubmitting: Bool
    let onChoose: (String) -> Void
    @State private var sendingOption: String?

    var body: some View {
        if item.message.metadata?.optionMedia.isEmpty == false {
            DecisionChoices(item: item, isSubmitting: isSubmitting, onChoose: onChoose)
        } else {
            VStack(spacing: 8) {
                ForEach(Array(item.options.prefix(9).enumerated()), id: \.offset) { index, option in
                    choice(option, index: index)
                }
            }
            .disabled(isSubmitting)
            .onChange(of: isSubmitting) { _, sending in if !sending { sendingOption = nil } }
        }
    }

    @ViewBuilder
    private func choice(_ option: String, index: Int) -> some View {
        let primary = index == 0
        let button = Button {
            sendingOption = option
            onChoose(option)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: option).font(.body.weight(.semibold))
                    if let description = item.message.metadata?.optionDescription(for: option) {
                        Text(verbatim: description).font(.caption)
                            .foregroundStyle(primary ? AnyShapeStyle(.white.opacity(0.85)) : AnyShapeStyle(.secondary))
                    }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if sendingOption == option {
                    ProgressView().controlSize(.small)
                } else {
                    Text(verbatim: "⌘\(index + 1)").font(.caption.monospacedDigit())
                        .foregroundStyle(primary ? AnyShapeStyle(.white.opacity(0.7)) : AnyShapeStyle(.tertiary))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 24, alignment: .leading)
        }
        .buttonStyle(SheetChoiceStyle(isPrimary: primary))
        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
        .accessibilityIdentifier("message-detail.choice.\(index)")
        button.modifier(DefaultChoice(isDefault: option == item.defaultOption))
    }
}

/// Drawn explicitly so the choices keep their accent fill when the window is not key, where
/// system prominent buttons turn grey.
private struct SheetChoiceStyle: ButtonStyle {
    let isPrimary: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return configuration.label
            .foregroundStyle(isPrimary ? AnyShapeStyle(.white) : AnyShapeStyle(Color.accentColor))
            .padding(.horizontal, 16)
            .padding(.vertical, 11)
            .background(shape.fill(isPrimary ? Color.accentColor
                : Color.accentColor.opacity(configuration.isPressed ? 0.18 : 0.1)))
            .overlay(shape.strokeBorder(Color.accentColor.opacity(isPrimary ? 0 : 0.45), lineWidth: 1))
            .brightness(isPrimary && configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.5)
            .contentShape(shape)
    }
}

/// Return answers with the default option, as the Island's option popup does.
private struct DefaultChoice: ViewModifier {
    let isDefault: Bool

    func body(content: Content) -> some View {
        if isDefault { content.keyboardShortcut(.defaultAction) } else { content }
    }
}
