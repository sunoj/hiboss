// Native settings chrome for horizontal bars and the folded Duo rail.
// Exports the settings page modifier and its labeled back control.

import SwiftUI
import UIKit

struct SettingsBackButton: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button { dismiss() } label: {
            Label("Back", systemImage: "chevron.backward")
        }
        .accessibilityIdentifier("settings-back")
    }
}

extension EnvironmentValues {
    @Entry var settingsConnectionStatus: SettingsConnectionStatus?
}

struct SettingsConnectionToolbar: View {
    @Environment(\.settingsConnectionStatus) private var status

    var body: some View {
        if let status {
            Image(systemName: status.symbol)
                .foregroundStyle(status.color)
                .accessibilityLabel(Text(verbatim: status.title))
        }
    }
}

private struct SettingsPage: ViewModifier {
    @ObservedObject var preferences: PreferencesStore

    func body(content: Content) -> some View {
        content
            .settingsBackToolbar()
            .toolbar {
                if preferences.isDirty || preferences.isSaving {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            Task { await preferences.save() }
                        } label: {
                            Label("Save Changes", systemImage: "checkmark")
                        }
                        .disabled(preferences.isSaving)
                        .accessibilityIdentifier("settings-preferences-save")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) { SettingsConnectionToolbar() }
            }
    }
}

private struct SettingsContentWidth: ViewModifier {
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        GeometryReader { geometry in
            content
                .frame(maxWidth: ReadableWidth.maximum)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(direction == .leftToRight ? .trailing : .leading, railOverlap(in: geometry))
        }
    }

    private func railOverlap(in geometry: GeometryProxy) -> CGFloat {
        guard let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow)
        else { return 0 }
        let insets = window.safeAreaInsets
        guard insets.right > 0, ColumnLayout.drawsRail(leading: insets.left, trailing: insets.right)
        else { return 0 }
        // A sheet can stretch across the rail even when its window reports a trailing safe area.
        let safeTrailingEdge = window.bounds.maxX - insets.right
        return max(0, geometry.frame(in: .global).maxX - safeTrailingEdge)
    }
}

extension View {
    func settingsContentWidth() -> some View { modifier(SettingsContentWidth()) }

    func settingsPage() -> some View {
        settingsBackToolbar()
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { SettingsConnectionToolbar() }
            }
    }

    func settingsPage(preferences: PreferencesStore) -> some View {
        modifier(SettingsPage(preferences: preferences))
    }

    fileprivate func settingsBackToolbar() -> some View {
        settingsContentWidth()
            .background { SettingsSafeAreaProbe() }
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { SettingsBackButton() }
            }
    }
}

// Measure the window boundary independently of the Form's own geometry in UI tests.
struct SettingsSafeAreaProbe: View {
    var body: some View {
        #if DEBUG
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_SETTINGS_GEOMETRY"] == "1" {
            SettingsWindowBoundary()
        }
        #endif
    }
}

#if DEBUG
private struct SettingsWindowBoundary: UIViewRepresentable {
    func makeUIView(context: Context) -> BoundaryView {
        let view = BoundaryView()
        view.isAccessibilityElement = true
        view.accessibilityIdentifier = "settings-window-boundary"
        return view
    }

    func updateUIView(_ view: BoundaryView, context: Context) {}

    final class BoundaryView: UIView {
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let window else { return }
            accessibilityLabel = String(window.bounds.maxX - window.safeAreaInsets.right)
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            setNeedsLayout()
        }
    }
}
#endif
