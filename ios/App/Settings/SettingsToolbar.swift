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
    @Entry var shellConnectionStatus: SettingsConnectionStatus?
}

struct ShellConnectionSymbol: View {
    @Environment(\.shellConnectionStatus) private var status

    var body: some View {
        if let status {
            ConnectionDot(state: status.configured ? status.state : .disconnected,
                          retriesFailures: status.configured)
        }
    }
}

/// A wide window presents a page sheet, but the sheet's own width decides its columns.
struct SettingsSheet: View {
    let wideWindow: Bool
    let content: SettingsView

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            columns(in: proxy.size.width + insets.leading + insets.trailing)
        }
        .adaptivePageSheet(wide: wideWindow)
    }

    private func columns(in width: CGFloat) -> SettingsView {
        var view = content
        view.listWidth = ColumnLayout.listWidth(forSheetWidth: width)
        return view
    }
}

extension View {
    @ViewBuilder func adaptivePageSheet(wide: Bool) -> some View {
        if #available(iOS 18, *), wide {
            presentationSizing(.page).presentationDragIndicator(.visible)
        } else {
            presentationDetents([.large]).presentationDragIndicator(.visible)
        }
    }
}

private struct SettingsPage: ViewModifier {
    @ObservedObject var preferences: PreferencesStore
    let showsBack: Bool

    func body(content: Content) -> some View {
        content
            .settingsBackToolbar(showsBack: showsBack)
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
                ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
            }
    }
}

private struct SettingsContentWidth: ViewModifier {
    @Environment(\.layoutDirection) private var direction
    @Environment(\.listColumnBesideDetail) private var besideDetail
    @State private var insets = SettingsSideInsets()

    func body(content: Content) -> some View {
        content
            // Form paints grouped cards within its scroll content margins.
            .contentMargins(.leading, Space.m + (direction == .leftToRight ? insets.left : insets.right),
                            for: .scrollContent)
            .contentMargins(.trailing, Space.m + (direction == .leftToRight ? insets.right : insets.left),
                            for: .scrollContent)
            .frame(maxWidth: ReadableWidth.maximum)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Past the readable width the Form paints nothing; the sidebar keeps the system's own.
            .background { if !besideDetail { Color(.systemGroupedBackground).ignoresSafeArea() } }
            .background { SettingsWindowInsets { insets = $0 } }
    }
}

private struct SettingsSideInsets: Equatable {
    var left: CGFloat = 0
    var right: CGFloat = 0
}

private struct SettingsWindowInsets: UIViewRepresentable {
    let onChange: (SettingsSideInsets) -> Void

    func makeUIView(context: Context) -> MeasurementView {
        let view = MeasurementView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: MeasurementView, context: Context) {
        view.onChange = onChange
        view.setNeedsLayout()
    }

    final class MeasurementView: UIView {
        var onChange: ((SettingsSideInsets) -> Void)?
        private var reported = SettingsSideInsets()

        override func didMoveToWindow() {
            super.didMoveToWindow()
            setNeedsLayout()
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            setNeedsLayout()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            DispatchQueue.main.async { [weak self] in self?.reportInsets() }
        }

        private func reportInsets() {
            // The navigation container holds still while a page slides in; the page itself does not.
            let controller = hostingController
            guard let window, let page = (controller?.navigationController ?? controller)?.view,
                  ColumnLayout.drawsRail(leading: window.safeAreaInsets.left,
                                         trailing: window.safeAreaInsets.right) else {
                report(SettingsSideInsets())
                return
            }
            // Only the part of the rail this page lies under: a page sheet stops short of it.
            let frame = page.convert(page.bounds, to: window)
            let safe = window.bounds.inset(by: window.safeAreaInsets)
            report(SettingsSideInsets(left: max(0, safe.minX - frame.minX), right: max(0, frame.maxX - safe.maxX)))
        }

        private func report(_ insets: SettingsSideInsets) {
            guard let onChange, insets != reported else { return }
            reported = insets
            onChange(insets)
        }
    }
}

extension View {
    func settingsContentWidth() -> some View { modifier(SettingsContentWidth()) }

    func settingsPage(showsBack: Bool = true) -> some View {
        settingsBackToolbar(showsBack: showsBack)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { ShellConnectionSymbol() }
            }
    }

    func settingsPage(preferences: PreferencesStore, showsBack: Bool = true) -> some View {
        modifier(SettingsPage(preferences: preferences, showsBack: showsBack))
    }

    fileprivate func settingsBackToolbar(showsBack: Bool) -> some View {
        settingsContentWidth()
            .background { SettingsSafeAreaProbe() }
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden()
            .toolbar {
                if showsBack { ToolbarItem(placement: .topBarLeading) { SettingsBackButton() } }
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
