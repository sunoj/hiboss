// Today’s single-column decision deck and short reply receipt.
// Uses the shared DecisionTicket and InboxStore reply admission.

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
    @State private var selectedID: MessageID?
    @State private var receipt: Receipt?
    @State private var optionsLocked = false
    @State private var ticketHeight: CGFloat = 0
    @State private var drag: CGFloat = 0

    private struct Receipt {
        let choice: String
        let question: String
        let height: CGFloat
    }

    private var index: Int { items.firstIndex { $0.id == selectedID } ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if receipt != nil || items.indices.contains(index) {
                let peekCount = min(2, max(0, items.count - (receipt == nil ? 1 : 0)))
                slot
                    .background(alignment: .bottom) { peeks(peekCount) }
                    .padding(.bottom, CGFloat(peekCount * 12))
                if receipt == nil { deckSummary }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var slot: some View {
        if let receipt {
            VStack(alignment: .leading, spacing: 12) {
                Label("Reply sent.", systemImage: "checkmark").foregroundStyle(Theme.positive)
                Text(verbatim: receipt.choice).font(.title2.bold())
                Text(verbatim: receipt.question).font(.headline)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: receipt.height, alignment: .topLeading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("today-ticket-receipt")
        } else if items.indices.contains(index) {
            ticket(items[index])
        }
    }

    private func ticket(_ item: AttentionItem) -> some View {
        let content = makeTicket(item, at: index)
            .id(item.id)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { ticketHeight = $0 }
            .offset(x: reduceMotion ? 0 : drag)
            .rotationEffect(.degrees(reduceMotion ? 0 : Double(drag / 45)))
            .background(alignment: .top) {
                if !reduceMotion, abs(drag) > 12 {
                    let neighbor = index + step(for: drag)
                    if items.indices.contains(neighbor) {
                        makeTicket(items[neighbor], at: neighbor)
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
        if items.count == 1 {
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

    private func makeTicket(_ item: AttentionItem, at index: Int) -> some View {
        let message = item.message
        let position = items.count > 1 ? String(localized: "\(String(index + 1)) of \(String(items.count))") : nil
        let branch = message.sessionBranch.flatMap { $0 == item.project ? nil : $0 }
        let project = [item.project, branch].compactMap { $0 }.joined(separator: " / ")
        let next: (() -> Void)? = index + 1 < items.count ? { move(1) } : nil
        let previous: (() -> Void)? = index > 0 ? { move(-1) } : nil
        return DecisionTicket(message: message, projectLine: project, agent: message.displayName,
                              store: inbox, onChoose: { choose($0, item: item) },
                              today: .init(position: position,
                                           questionIdentifier: "home-message-\(item.id.rawValue)",
                                           minimumHeight: textSize.isAccessibilitySize ? 0 : (wide ? 311 : 280),
                                           showsContext: wide,
                                           locked: optionsLocked, offline: offline,
                                           unavailable: inbox.answerability(for: item.id).label,
                                           open: { open(item.id) },
                                           openSession: sessionAction(for: message),
                                           next: next, previous: previous))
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
            let other = items.filter { receipt != nil || $0.id != items[index].id }[layer]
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
    }

    @ViewBuilder private var deckSummary: some View {
        if questionnaireCount > 0 {
            let questionnaires = Text(verbatim: questionnaireCount == 1
                ? String(localized: "1 questionnaire below")
                : String(localized: "\(String(questionnaireCount)) questionnaires below"))
                .accessibilityIdentifier("today-ticket-questionnaire-summary")
            if items.count > 1 {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) {
                        swipeSummary.fixedSize()
                        Text(verbatim: "·")
                        questionnaires.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        swipeSummary
                        questionnaires
                    }
                }
                .font(.footnote).foregroundStyle(Theme.ink2)
            } else {
                questionnaires.font(.footnote).foregroundStyle(Theme.ink2)
            }
        } else if items.count > 1 {
            swipeSummary
        }
    }

    private var swipeSummary: some View {
        let others = items.enumerated().filter { $0.offset != index }.map(\.element)
        return HStack(spacing: 5) {
            Text("Swipe for \(String(others.count)) more:")
            ForEach(others.prefix(2)) { item in
                let priority = MessagePriority(raw: item.message.priority)
                if item.id != others.first?.id { Text(verbatim: "·") }
                HStack(spacing: 3) {
                    Text(String(localized: priority.localizedTitle))
                    if let deadline = item.expiresAt {
                        CountdownText(deadline: deadline, tint: priority.textColor, bare: true, ticketStyle: true)
                    } else {
                        Text("No deadline")
                    }
                }
            }
            if others.count > 2 { Text(verbatim: "+\(others.count - 2)") }
        }
        .font(.footnote).foregroundStyle(Theme.ink2).lineLimit(1)
        .accessibilityIdentifier("today-ticket-swipe-summary")
    }

    private func move(_ offset: Int) {
        guard receipt == nil, items.indices.contains(index + offset) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            selectedID = items[index + offset].id
        }
    }

    private func choose(_ choice: String, item: AttentionItem) {
        guard !optionsLocked, !offline,
              items.indices.contains(index), items[index].id == item.id else { return }
        optionsLocked = true
        selectedID = item.id
        let successor = items.dropFirst(index + 1).first?.id ?? items.first?.id
        let height = ticketHeight
        Task {
            defer { optionsLocked = false }
            if let error = await inbox.replyWithFeedback(choice, to: item.id) {
                reportError(error)
                return
            }
            guard let settlement = inbox.settlement(for: item.id),
                  !settlement.isAutoDefault,
                  settlement.answer == choice.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            showsReceipt = true
            receipt = Receipt(choice: choice, question: item.message.messageText.title, height: height)
            try? await Task.sleep(for: .seconds(1.2))
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                if selectedID == item.id { selectedID = successor }
                receipt = nil
                showsReceipt = false
            }
            try? await Task.sleep(for: .seconds(0.5))
        }
    }
}


/// Begin only on horizontal intent so the vertical Today scroll can keep its own pan.
@available(iOS 18, *)
private struct TodayDeckPan: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let offset = recognizer.translation(in: recognizer.view?.window).x
        switch recognizer.state {
        case .began, .changed: changed(offset)
        case .ended: ended(offset)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let translation = pan.translation(in: pan.view?.window)
            return abs(translation.x) > abs(translation.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool { other is UITapGestureRecognizer || other is UILongPressGestureRecognizer }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { other.view is UIScrollView }
    }
}
