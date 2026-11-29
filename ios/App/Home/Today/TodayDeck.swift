// Today’s single-column decision deck. An answered ticket, from this iPhone or another device,
// settles in place (the chosen option checks in, who answered fades in), then the next ticket rises.
// Uses the shared DecisionTicket, DecisionTicketResolved and InboxStore reply admission.

import HibossKit
import SwiftUI
import UIKit

struct TodayDeck: View {
    let items: [AttentionItem]
    @ObservedObject var inbox: InboxStore
    let questionnaireCount: Int
    let offline: Bool
    let wide: Bool
    let open: (MessageID) -> Void
    let openSession: (SessionRoute) -> Void
    let reportError: (String) -> Void
    @Binding var showsReceipt: Bool
    @Environment(\.layoutDirection) private var direction
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @Binding var selectedID: MessageID?
    @State private var resolved: Resolved?
    @State private var shown: Shown?
    @State private var choosingID: MessageID?
    @State private var optionsLocked = false
    @State private var ticketHeight: CGFloat = 0
    @State private var drag: CGFloat = 0
    @State private var advancing = false

    /// The answered ticket held in place until the next one rises.
    private struct Resolved {
        let item: AttentionItem
        let position: Int
        let count: Int
        let resolution: DecisionTicketResolution
        let height: CGFloat
    }

    /// The ticket on screen, remembered so an answer from another device can still be shown.
    private struct Shown: Equatable {
        let item: AttentionItem
        let position: Int
        let count: Int
    }

    private var index: Int { items.firstIndex { $0.id == selectedID } ?? 0 }
    private var others: [AttentionItem] {
        let current = resolved?.item.id ?? (items.indices.contains(index) ? items[index].id : nil)
        return items.filter { $0.id != current }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if resolved != nil || items.indices.contains(index) {
                let peekCount = min(2, others.count)
                slot
                    .background(alignment: .bottom) { peeks(peekCount) }
                    .padding(.bottom, CGFloat(peekCount * 12))
                if resolved == nil {
                    TodayDeckSummary(others: others, questionnaireCount: questionnaireCount)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear(perform: remember)
        .onChange(of: selectedID) { remember() }
        .onChange(of: items) { settleVanished() }
    }

    @ViewBuilder private var slot: some View {
        if let current = displayed {
            ticket(current.item, position: current.position, count: current.count, resolution: current.resolution)
        }
    }

    /// One branch for live and answered tickets, so an answer settles in place instead of swapping views.
    private var displayed: (item: AttentionItem, position: Int, count: Int, resolution: DecisionTicketResolution?)? {
        if let resolved { return (resolved.item, resolved.position, resolved.count, resolved.resolution) }
        guard items.indices.contains(index) else { return nil }
        return (items[index], index, items.count, nil)
    }

    private func ticket(_ item: AttentionItem, position: Int, count: Int,
                        resolution: DecisionTicketResolution?) -> some View {
        let content = makeTicket(item, at: position, count: count, resolution: resolution)
            .id(item.id)
            .transition(advancing ? Self.advance : .opacity)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { ticketHeight = $0 }
            .offset(x: reduceMotion ? 0 : drag)
            .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag / 45)))
            .background(alignment: .top) {
                if !reduceMotion, abs(drag) > 12 {
                    let neighbor = index + step(for: drag)
                    if resolution == nil, items.indices.contains(neighbor) {
                        makeTicket(items[neighbor], at: neighbor, count: items.count, resolution: nil)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
            .clipped()
            .contentShape(Rectangle())
        return swipeable(content)
    }

    @ViewBuilder private func swipeable<Content: View>(_ content: Content) -> some View {
        if items.count == 1 || resolved != nil {
            content
        } else if #available(iOS 18, *) {
            content.gesture(TodayDeckPan(changed: showDrag, ended: finishDrag))
        } else {
            content.highPriorityGesture(DragGesture(minimumDistance: 20)
                .onChanged { value in
                    if abs(value.translation.width) > abs(value.translation.height) {
                        showDrag(value.translation.width)
                    }
                }
                .onEnded { value in
                    let translation = value.translation
                    finishDrag(abs(translation.width) > abs(translation.height) ? translation.width : 0)
                })
        }
    }

    private func showDrag(_ offset: CGFloat) {
        guard items.indices.contains(index + step(for: offset)) else { return }
        drag = offset
    }

    private func finishDrag(_ offset: CGFloat) {
        drag = 0
        if abs(offset) > 55 { move(step(for: offset)) }
    }

    private func step(for translation: CGFloat) -> Int {
        (translation < 0) == (direction == .leftToRight) ? 1 : -1
    }

    private func makeTicket(_ item: AttentionItem, at index: Int, count: Int,
                            resolution: DecisionTicketResolution?) -> some View {
        let message = item.message
        let position = String(localized: "\(String(index + 1)) of \(String(count))")
        let branch = MessagePresentation.additionalBranch(message.sessionBranch, in: item.project)
        let project = [item.project, branch].compactMap { $0 }.joined(separator: " / ")
        let next: (() -> Void)? = index + 1 < items.count ? { move(1) } : nil
        let previous: (() -> Void)? = index > 0 ? { move(-1) } : nil
        return DecisionTicket(message: message, projectLine: project, agent: message.displayName,
                              store: inbox, onChoose: { choose($0, item: item) },
                              today: .init(position: position,
                                           questionIdentifier: "home-message-\(item.id.rawValue)",
                                           minimumHeight: minimumHeight(resolution),
                                           showsContext: wide,
                                           locked: optionsLocked, offline: offline,
                                           unavailable: inbox.answerability(for: item.id).label,
                                           open: { open(item.id) },
                                           openSession: sessionAction(for: message),
                                           next: resolution == nil ? next : nil,
                                           previous: resolution == nil ? previous : nil,
                                           resolution: resolution))
    }

    /// An answered ticket keeps the height it had, so the cards below do not jump.
    private func minimumHeight(_ resolution: DecisionTicketResolution?) -> CGFloat {
        let base: CGFloat = textSize.isAccessibilitySize ? 0 : (wide ? 311 : 280)
        guard resolution != nil, let height = resolved?.height else { return base }
        return max(base, height)
    }

    private func sessionAction(for message: HistoryMessage) -> (() -> Void)? {
        guard let id = message.sessionId, !id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return { openSession(SessionRoute(message: message)) }
    }

    private func peeks(_ count: Int) -> some View {
        ForEach(Array((0..<count).reversed()), id: \.self) { layer in
            let shape = RoundedRectangle(cornerRadius: 16)
            let other = others[layer]
            let tint = MessagePriority(raw: other.message.priority).textColor
            shape.fill(Theme.surface)
                .overlay { shape.fill(tint.opacity(0.08)) }
                .overlay { shape.strokeBorder(tint.opacity(0.3)) }
                .frame(height: 30)
                .padding(.horizontal, CGFloat((layer + 1) * 10))
                .offset(y: CGFloat((layer + 1) * 12))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .animation(reduceMotion ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: others.map(\.id))
    }

    private func move(_ offset: Int) {
        guard resolved == nil, items.indices.contains(index + offset) else { return }
        advancing = false
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            selectedID = items[index + offset].id
        }
    }

    private func choose(_ choice: String, item: AttentionItem) {
        guard !optionsLocked, !offline,
              items.indices.contains(index), items[index].id == item.id else { return }
        optionsLocked = true
        choosingID = item.id
        selectedID = item.id
        let shownAt = Shown(item: item, position: index, count: items.count)
        Task {
            defer {
                optionsLocked = false
                choosingID = nil
            }
            if let error = await inbox.replyWithFeedback(choice, to: item.id) {
                reportError(error)
                return
            }
            guard let settlement = inbox.settlement(for: item.id),
                  !settlement.isAutoDefault,
                  settlement.answer == choice.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            let resolution = DecisionTicketResolution(answer: choice, attribution: Text("Reply sent."),
                                                      isAutoDefault: false)
            await present(shownAt, resolution: resolution, linger: .seconds(1.4))
        }
    }

    private func remember() {
        guard resolved == nil, items.indices.contains(index) else { return }
        shown = Shown(item: items[index], position: index, count: items.count)
    }

    /// The ticket on screen left the deck without a choice made here: another device answered it,
    /// or the server's default did. Show who, the way a local choice is shown, then advance.
    private func settleVanished() {
        defer { remember() }
        guard let shown, resolved == nil, choosingID != shown.item.id,
              !items.contains(where: { $0.id == shown.item.id }),
              let settlement = inbox.settlement(for: shown.item.id) else { return }
        let resolution = DecisionTicketResolution(answer: settlement.answer, attribution: settlement.attribution,
                                                  isAutoDefault: settlement.isAutoDefault)
        Task { await present(shown, resolution: resolution, linger: .seconds(2.2)) }
    }

    private func present(_ shown: Shown, resolution: DecisionTicketResolution, linger: Duration) async {
        showsReceipt = true
        resolved = Resolved(item: shown.item, position: shown.position, count: shown.count,
                            resolution: resolution, height: ticketHeight)
        try? await Task.sleep(for: linger)
        let rest = items.filter { $0.id != shown.item.id }
        advancing = true
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.86)) {
            selectedID = rest.indices.contains(shown.position) ? rest[shown.position].id : rest.first?.id
            resolved = nil
            showsReceipt = false
        }
    }

    /// The answered ticket lifts away; the next one rises from the stack behind it.
    private static let advance = AnyTransition.asymmetric(
        insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)).combined(with: .offset(y: 24)),
        removal: .opacity.combined(with: .scale(scale: 0.97)).combined(with: .offset(y: -28))
    )
}
