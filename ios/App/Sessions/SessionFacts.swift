// Session inventory facts and freshness, with absent server fields omitted.
// Exports SessionFactsStore and SessionFactsHeader for threads and decision provenance.
// Dependencies: HibossKit SessionsServing/ProjectSession, SwiftUI, and Theme.

import HibossKit
import SwiftUI

extension ProjectSession {
    var agentDisplayName: String? { SessionAgentDisplay.name(agentName) }
    var inventoryStartedDate: Date? { startedAt.flatMap(ISOTimestamp.date(from:)) }
    var inventoryLastSeenDate: Date? { lastSeenAt.flatMap(ISOTimestamp.date(from:)) }
}

@MainActor
final class SessionFactsStore: ObservableObject {
    @Published private(set) var sessions: [ProjectSession] = []
    @Published private(set) var session: ProjectSession?
    @Published private(set) var error: String?

    /// The loaded session only when it is the one asked for: a view that moves to another message
    /// never shows the previous session's project or agent while the new one loads or fails.
    func session(for id: String?) -> ProjectSession? {
        guard let id, let session, session.id == id else { return nil }
        return session
    }

    func load(id: String, api: (any SessionsServing)?) async {
        if session?.id != id { session = nil }
        guard let api else { return }
        do {
            let sessions = try await api.sessionInventory().sessions
            guard !Task.isCancelled else { return }
            self.sessions = sessions
            session = sessions.first { $0.id == id }
            error = nil
        } catch {
            guard !Task.isCancelled else { return }
            self.error = error.localizedDescription
        }
    }
}

struct SessionFactsHeader: View {
    let session: ProjectSession
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                DisclosureGroup("Session facts") { details }
                    .frame(minHeight: 44)
            } else { details }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("session-facts")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 2) {
            identityRows.font(.caption).foregroundStyle(Theme.ink2)
            if let step = clean(session.statusText) ?? clean(session.status) {
                Text(verbatim: step).font(.caption).foregroundStyle(Theme.positive)
                    .fixedSize(horizontal: false, vertical: true)
            }
            timingRows.font(.caption2).foregroundStyle(Theme.ink3)
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var identityRows: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) { identity }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { identity }
                VStack(alignment: .leading, spacing: 2) { identity }
            }
        }
    }

    @ViewBuilder private var timingRows: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) { timing }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { timing }
                VStack(alignment: .leading, spacing: 2) { timing }
            }
        }
    }

    @ViewBuilder private var identity: some View {
        if let agent = clean(session.agentDisplayName) {
            Text(verbatim: agent).fixedSize(horizontal: false, vertical: true)
        }
        if let host = clean(session.host) ?? SessionAgentDisplay.host(session.agentName) {
            Label { Text(verbatim: host) } icon: { Image(systemName: "desktopcomputer") }
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var timing: some View {
        if let date = session.inventoryLastSeenDate {
            RecordedTimeText(date: date) { Text("Last activity \($0)") }
                .fixedSize(horizontal: false, vertical: true)
        }
        if let date = session.inventoryStartedDate {
            RecordedTimeText(date: date) { Text("Started \($0)") }
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func clean(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else { return nil }
        return value
    }
}

enum SessionAgentDisplay {
    static func name(_ identity: String?) -> String? {
        identity?.split(separator: "@", maxSplits: 1).first.map(String.init)
    }

    static func host(_ identity: String?) -> String? {
        identity?.split(separator: "@", maxSplits: 1).dropFirst().first.map(String.init)
    }
}
