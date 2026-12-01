// The session facts under the cards in the wide iPad trailing column: agent, machine, branch and
// when it started. Absent server fields are omitted; with no facts loaded nothing renders, so the
// section only ever appears below the cards and never moves them.
// Exports: SessionCardsColumnFacts. Dependencies: SwiftUI, HibossKit ProjectSession, AttributeRow.

import HibossKit
import SwiftUI

struct SessionCardsColumnFacts: View {
    let session: ProjectSession?

    var body: some View {
        if let session, hasFacts(session) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Session details").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                rows(session).font(.footnote)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("session-cards-column-facts")
        }
    }

    @ViewBuilder private func rows(_ session: ProjectSession) -> some View {
        if let agent = Self.clean(session.agentDisplayName) {
            AttributeRow(icon: "cpu", label: "Agent") { Text(verbatim: agent) }
        }
        if let host = Self.machine(session) {
            AttributeRow(icon: "desktopcomputer", label: "Machine") { Text(verbatim: host) }
        }
        if let branch = Self.clean(session.branch) {
            AttributeRow(icon: "arrow.triangle.branch", label: "Branch") {
                Text(verbatim: branch).monospaced().lineLimit(1).truncationMode(.middle)
            }
        }
        if let date = session.inventoryStartedDate {
            AttributeRow(icon: "clock", label: "Started") { RecordedTimeText(date: date) }
        }
    }

    private func hasFacts(_ session: ProjectSession) -> Bool {
        Self.clean(session.agentDisplayName) != nil || Self.machine(session) != nil
            || Self.clean(session.branch) != nil || session.inventoryStartedDate != nil
    }

    private static func machine(_ session: ProjectSession) -> String? {
        clean(session.host) ?? clean(SessionAgentDisplay.host(session.agentName))
    }

    private static func clean(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }
}
