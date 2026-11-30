// Today's blocking questionnaires: a form an agent is waiting on belongs beside "Your call",
// not only in Watching. Each row opens its panel, where the form is answered.
// Exports: TodayForm, PanelsModel.todayForms(now:), TodayFormsSection.
// Dependencies: SwiftUI, HibossKit PanelsModel/PendingQuestionnaire, DecisionDeadline, TodayStyle.

import HibossKit
import SwiftUI

struct TodayForm: Identifiable, Equatable {
    let request: PendingQuestionnaire
    let panelTitle: String
    let source: String
    var id: String { request.requestId }
    var expiresAt: Date? { panelDate(request.expiresAt) }
}

extension TodayForm {
    /// Blocking, unexpired requests on panels the wall shows under Needs input (panel id to
    /// title and source). An optional questionnaire stays in that filter only.
    static func select(_ requests: [PendingQuestionnaire], visible: [String: (title: String, source: String)],
                       now: Date) -> [TodayForm] {
        requests.compactMap { request in
            guard request.blocking, let panel = visible[request.panelId],
                  panelDate(request.expiresAt).map({ $0 > now }) ?? true else { return nil }
            return TodayForm(request: request, panelTitle: panel.title, source: panel.source)
        }
    }
}

extension PanelsModel {
    /// Archive hides any card, so a form on an archived panel stays in Watching.
    func todayForms(now: Date) -> [TodayForm] {
        let visible = Dictionary(tiles(in: .needsInput).map { ($0.id, (title: $0.fixture.title, source: $0.sourceLabel)) },
            uniquingKeysWith: { first, _ in first })
        return TodayForm.select(pendingQuestionnaires, visible: visible, now: now)
    }
}

struct TodayFormsSection: View {
    let forms: [TodayForm]
    let now: Date
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L("Forms waiting")).font(.headline).padding(.bottom, 4)
            ForEach(forms) { form in row(form) }
        }
        .accessibilityIdentifier("today.forms")
    }

    private func row(_ form: TodayForm) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "list.bullet.clipboard").font(.title3).foregroundStyle(TodayStyle.signal)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: form.request.title).font(.callout.weight(.semibold)).lineLimit(2)
                Text(verbatim: "\(form.panelTitle) · \(form.source)").font(.caption)
                    .foregroundStyle(TodayStyle.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            DecisionDeadline(expiresAt: form.expiresAt, now: now)
            Button(L("Answer…")) { open(form.request.panelId) }
                .buttonStyle(AnswerButtonStyle())
                .accessibilityIdentifier("today.form.answer.\(form.id)")
        }
        .padding(14)
        .background(TodayStyle.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

/// Accent-filled even when the window is not key, where system prominent buttons turn grey.
private struct AnswerButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 7)
            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .contentShape(Rectangle())
    }
}
