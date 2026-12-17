// macOS project identity lookup and session names without changing shared models.
// Exports: ProjectSession presentation helpers, sessionInventory environment, ProjectLabelView.
// Dependencies: SwiftUI and HibossKit project inventory.

import HibossKit
import SwiftUI

extension ProjectSession {
    var namedLabel: String {
        let base = label?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = base.flatMap { $0.isEmpty ? nil : $0 } ?? displayLabel
        let suffix = nickname?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return suffix.isEmpty ? title : "\(title) · \(suffix)"
    }

    var avatarProject: ProjectIdentity {
        projectRef ?? ProjectIdentity(id: projectId ?? projectSlug ?? id,
            slug: projectSlug ?? displayLabel, displayName: projectSlug ?? displayLabel)
    }
}

private struct SessionInventoryKey: EnvironmentKey {
    static let defaultValue: SessionInventory? = nil
}

extension EnvironmentValues {
    /// The account's session inventory; views look sessions up by id instead of scanning a list.
    var sessionInventory: SessionInventory? {
        get { self[SessionInventoryKey.self] }
        set { self[SessionInventoryKey.self] = newValue }
    }
}

struct ProjectLabelView: View {
    let slug: String
    @Environment(\.sessionInventory) private var inventory

    var body: some View {
        let project = inventory?.sessions(named: [slug])
            .first { ($0.projectRef?.slug ?? $0.projectSlug) == slug }?.avatarProject
            ?? ProjectIdentity(id: slug, slug: slug, displayName: slug)
        HStack(spacing: 6) {
            ProjectAvatarView(project: project, size: 20)
            Text(verbatim: project.displayName)
        }
    }
}
