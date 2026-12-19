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
    /// Set when a settle's linger ends; the advance then runs in the view with the live `items`.
    @State private var finishedToken: UUID?

    /// The answered ticket held in place until the next one rises.
    private struct Resolved {
        let token = UUID()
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
                // Kept through the settle, so the content below the deck does not jump up and back.
                TodayDeckSummary(others: others, questionnaireCount: questionnaireCount)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear(perform: remember)
        .onChange(of: selectedID) { remember() }
        .onChange(of: items) { settleVanished() }
        .onChange(of: finishedToken) { advance() }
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
        // The gesture stays attached while a ticket settles (showDrag ignores it then), so the view is not
        // rebuilt and a drag cut short by a remote answer still ends and resets.
        if (resolved?.count ?? items.count) == 1 {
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
        guard resolved == nil, items.indices.contains(index + step(for: offset)) else { return }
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
                                           locked: optionsLocked,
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
        guard !optionsLocked, items.indices.contains(index), items[index].id == item.id else { return }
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
            // The boss already moved on to another ticket: do not pull them back to this one.
            guard selectedID == item.id else { return }
            let resolution = DecisionTicketResolution(answer: choice, attribution: String(localized: "Reply sent."),
                                                      isAutoDefault: false)
            await present(begin(shownAt, resolution: resolution), linger: .seconds(1.4))
        }
    }

    private func remember() {
        guard resolved == nil else { return }
        shown = items.indices.contains(index) ? Shown(item: items[index], position: index, count: items.count) : nil
    }

    /// The ticket on screen left the deck without a choice made here: another device answered it,
    /// or the server's default did. Show who, the way a local choice is shown, then advance.
    private func settleVanished() {
        defer { remember() }
        guard let shown, resolved == nil, choosingID != shown.item.id,
              !items.contains(where: { $0.id == shown.item.id }),
              let settlement = inbox.settlement(for: shown.item.id) else { return }
        let resolution = DecisionTicketResolution(answer: settlement.answer, attribution: settlement.attributionText,
                                                  isAutoDefault: settlement.isAutoDefault,
                                                  dismissed: settlement.dismissed)
        let token = begin(shown, resolution: resolution)
        AccessibilityNotification.Announcement("\(settlement.answer). \(settlement.attributionText)").post()
        let linger: Duration = UIAccessibility.isVoiceOverRunning ? .seconds(6) : .seconds(2.2)
        Task { await present(token, linger: linger) }
    }

    /// Settles the ticket in place, synchronously, so no other ticket renders in between.
    private func begin(_ shown: Shown, resolution: DecisionTicketResolution) -> UUID {
        drag = 0
        showsReceipt = true
        let settled = Resolved(item: shown.item, position: shown.position, count: shown.count,
                               resolution: resolution, height: ticketHeight)
        resolved = settled
        return settled.token
    }

    /// Waits out the linger, then hands the advance to the view. A Task holds a copy of this struct,
    /// so it must not read `items` itself: by now that copy may be stale.
    private func present(_ token: UUID, linger: Duration) async {
        try? await Task.sleep(for: linger)
        finishedToken = token
    }

    private func advance() {
        guard let token = finishedToken else { return }
        finishedToken = nil
        // Only the presentation that is still on screen advances the deck.
        guard let settled = resolved, settled.token == token else {
            if resolved == nil { showsReceipt = false }
            return
        }
        let rest = items.filter { $0.id != settled.item.id }
        advancing = true
        withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.86)) {
            selectedID = rest.indices.contains(settled.position) ? rest[settled.position].id : rest.first?.id
            resolved = nil
            showsReceipt = false
        }
        // An emptied deck keeps `selectedID` nil, so no onChange fires; forget the answered ticket here.
        remember()
    }

    /// The answered ticket lifts away; the next one rises from the stack behind it.
    private static let advance = AnyTransition.asymmetric(
        insertion: .opacity.combined(with: .scale(scale: 0.94, anchor: .bottom)).combined(with: .offset(y: 24)),
        removal: .opacity.combined(with: .scale(scale: 0.97)).combined(with: .offset(y: -28))
    )
}
