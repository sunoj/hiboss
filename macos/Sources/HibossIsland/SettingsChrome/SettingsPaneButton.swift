// A Settings sidebar row. The pending count belongs to the Devices destination.
// Selection uses both a highlight and the native accessibility trait.

import SwiftUI

struct SettingsPaneButton: View {
    let pane: SettingsPane
    let isSelected: Bool
    let pending: Int
    let choose: () -> Void

    static func identifier(for pane: SettingsPane) -> String {
        "settings.pane.\(pane.rawValue)"
    }

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 10) {
                Image(systemName: pane.icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(tint.gradient, in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                Text(verbatim: pane.title)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if pane == .devices && pending > 0 {
                    Text(pending, format: .number)
                        .font(.caption.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: Capsule())
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.16))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(Self.identifier(for: pane))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .layoutProbe(Self.identifier(for: pane))
    }

    private var tint: Color {
        switch pane {
        case .general, .about: .gray
        case .connection: .teal
        case .devices: .blue
        case .notifications: .red
        case .advanced: .purple
        }
    }
}
