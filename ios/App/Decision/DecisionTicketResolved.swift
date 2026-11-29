// The settled state of a decision ticket: the chosen option turns green and checks in, the rest fade,
// and who answered fades in a beat later (the macOS Island's resolved card, in the ticket's own layout).
// Exports: DecisionTicketResolved and DecisionTicketResolution.
// Dependencies: SwiftUI, HibossKit HistoryMessage, DecisionTicketOptionStack and Theme.

import HibossKit
import SwiftUI

struct DecisionTicketResolution {
    let answer: String
    /// "Reply sent." on this iPhone, "Answered on Mac mini" for another device.
    let attribution: Text
    let isAutoDefault: Bool
}

struct DecisionTicketResolved: View {
    let message: HistoryMessage
    let resolution: DecisionTicketResolution
    let sideBySide: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settled = false
    @State private var showsAttribution = false

    var body: some View {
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
            Label { resolution.attribution } icon: {
                Image(systemName: resolution.isAutoDefault ? "clock.arrow.circlepath" : "checkmark")
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(resolution.isAutoDefault ? Theme.ink2 : Theme.positive)
            .opacity(showsAttribution ? 1 : 0)
            .offset(y: showsAttribution ? 0 : 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(resolution.attribution)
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
        let shape = RoundedRectangle(cornerRadius: 14)
        let lit = chosen && settled
        return HStack(spacing: 10) {
            if let key {
                Text(verbatim: key).font(.caption.weight(.semibold))
                    .padding(4).frame(minWidth: 22, minHeight: 22)
                    .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.5)) }
            }
            Text(verbatim: title).font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if chosen {
                Image(systemName: resolution.isAutoDefault ? "clock.arrow.circlepath" : "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(resolution.isAutoDefault ? Theme.ink2 : Theme.positive)
                    .scaleEffect(settled ? 1 : 0.2)
                    .opacity(settled ? 1 : 0)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .frame(minHeight: 58, maxHeight: .infinity)
        .foregroundStyle(Theme.ink)
        .background(lit ? Theme.positive.opacity(0.14) : Color.primary.opacity(0.04), in: shape)
        .overlay { shape.strokeBorder(lit ? Theme.positive.opacity(0.55) : Color.primary.opacity(0.22)) }
        .opacity(!chosen && settled ? 0.38 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
