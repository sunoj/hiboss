// The settled state of a decision ticket: the chosen option turns green and checks in, the rest fade,
// and who answered fades in a beat later (the macOS Island's resolved card, in the ticket's own layout).
// Exports: DecisionTicketResolved and DecisionTicketResolution.
// Dependencies: SwiftUI, HibossKit HistoryMessage, DecisionTicketOptionStack and Theme.

import HibossKit
import SwiftUI

struct DecisionTicketResolution {
    let answer: String
    /// "Reply sent." on this iPhone, "Answered on Mac mini" for another device, already localized.
    let attribution: String
    let isAutoDefault: Bool
    var dismissed: DismissReason?
}

struct DecisionTicketResolved: View {
    let message: HistoryMessage
    let resolution: DecisionTicketResolution
    let sideBySide: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false
    @State private var showsAttribution = false

    var body: some View {
        if let reason = resolution.dismissed {
            Label { Text(verbatim: reason.outcomeTitle) } icon: { Image(systemName: "xmark.circle") }
                .foregroundStyle(Theme.ink2)
                .accessibilityIdentifier("today-ticket-resolved")
        } else {
            answeredTicket
        }
    }

    private var answeredTicket: some View {
        VStack(alignment: .leading, spacing: 10) {
            if options.contains(answer) {
                DecisionTicketOptionStack(sideBySide: sideBySide) {
                    ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                        row(option, key: DecisionTicketOption.key(at: index), chosen: option == answer)
                    }
                }
            } else {
                row(answer, key: nil, chosen: true)
            }
            Label { Text(verbatim: resolution.attribution) } icon: {
                Image(systemName: resolution.isAutoDefault ? "clock.arrow.circlepath" : "checkmark")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(resolution.isAutoDefault ? Theme.ink2 : Theme.positive)
            .opacity(showsAttribution ? 1 : 0)
            .offset(y: showsAttribution ? 0 : 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: resolution.attribution))
            .accessibilityIdentifier("today-ticket-attribution")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today-ticket-resolved")
        .onAppear(perform: animateIn)
    }

    private var options: [String] { message.options.map(trimmed) }
    private var answer: String { trimmed(resolution.answer) }

    private func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func animateIn() {
        guard !reduceMotion else {
            settled = true
            showsAttribution = true
            return
        }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.62).delay(0.05)) { settled = true }
        withAnimation(.easeOut(duration: 0.25).delay(0.4)) { showsAttribution = true }
    }

    private func row(_ title: String, key: String?, chosen: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
        // A timeout default is never drawn as the boss's choice: no green, no selected trait.
        let lit = chosen && settled && !resolution.isAutoDefault
        let detail = key == nil ? nil : message.metadata?.optionDescription(for: title)
        // Same anatomy as DecisionTicketOption, so settling never changes the ticket's height.
        return HStack(spacing: 10) {
            if sideBySide {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        keycap(key)
                        titleText(title)
                    }
                    OptionDescriptionText(text: detail)
                }
            } else {
                keycap(key)
                VStack(alignment: .leading, spacing: 2) {
                    titleText(title)
                    OptionDescriptionText(text: detail)
                }
            }
            Spacer(minLength: 0)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(minHeight: 58, maxHeight: .infinity)
        .foregroundStyle(Theme.ink)
        .background(lit ? Theme.positive.opacity(0.14) : Color.primary.opacity(0.04), in: shape)
        .overlay { shape.strokeBorder(lit ? Theme.positive.opacity(0.55) : Color.primary.opacity(0.22)) }
        // The check overlays the corner, so the settled row wraps its text exactly like the live option.
        .overlay(alignment: .topTrailing) {
            if chosen {
                Image(systemName: resolution.isAutoDefault ? "clock.arrow.circlepath" : "checkmark.circle.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(resolution.isAutoDefault ? Theme.ink2 : Theme.positive)
                    .background(Circle().fill(Theme.surface).padding(1))
                    .scaleEffect(settled ? 1 : 0.2)
                    .opacity(settled ? 1 : 0)
                    .offset(x: 6, y: -6)
            }
        }
        .opacity(!chosen && settled && !resolution.isAutoDefault ? 0.38 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen && !resolution.isAutoDefault ? .isSelected : [])
    }

    @ViewBuilder private func keycap(_ key: String?) -> some View {
        if let key {
            Text(verbatim: key).font(.caption.weight(.semibold))
                .padding(4).frame(minWidth: 22, minHeight: 22)
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.5)) }
        }
    }

    private func titleText(_ title: String) -> some View {
        Text(verbatim: title).font(.subheadline.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
    }
}
