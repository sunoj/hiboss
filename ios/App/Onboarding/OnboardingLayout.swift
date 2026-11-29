// Shared first-run layout and notification permission context.
// Uses safe-area geometry for top and bottom content in both phone postures.

import HibossKit
import SwiftUI
import UserNotifications

struct OnboardingLayout<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geometry in
            let insets = geometry.safeAreaInsets
            let wide = ColumnLayout.listWidth(forAvailableWidth: geometry.size.width
                                              + insets.leading + insets.trailing) != nil
            let usableHeight = max(0, geometry.size.height - Space.xxl * 2)
            ScrollView {
                Group {
                    if wide {
                        content.fixedSize(horizontal: false, vertical: true).frame(minHeight: usableHeight)
                    } else {
                        content.frame(minHeight: usableHeight, alignment: .topLeading)
                    }
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.xxl)
                .frame(maxWidth: wide ? .infinity : ReadableWidth.maximum)
                .environment(\.pairingColumns, wide)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Theme.paper.ignoresSafeArea())
    }
}

private extension EnvironmentValues {
    @Entry var pairingColumns = false
}

struct PairingStep<Intro: View, Actions: View>: View {
    var separatesActions = true
    @ViewBuilder let intro: Intro
    @ViewBuilder let actions: Actions
    @Environment(\.pairingColumns) private var wide

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: Space.xxl))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: Space.s))
        layout {
            VStack(alignment: .leading, spacing: Space.s) { intro }
                .frame(maxWidth: .infinity, alignment: .leading)
            if !wide && separatesActions { Spacer(minLength: Space.l) }
            VStack(alignment: .leading, spacing: Space.s) { actions }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FirstRunActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.hbBodyStrong)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.xs)
            .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
            .foregroundStyle(isEnabled ? Theme.onAccent : Theme.ink2)
            .background(isEnabled ? Theme.primaryAction : Theme.surface2, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

struct OnboardingNotificationContext: View {
    let onContinue: () -> Void

    var body: some View {
        PairingStep {
            Image(systemName: "bell.badge")
                .font(.title2)
                .foregroundStyle(Theme.ink2)
            Text("Hear about decisions in time").font(.hbH2)
            Text("""
                Agents ask with a deadline. When it passes without an answer, the agent uses its \
                preset default. Only an explicit approval counts.
                """)
                .font(.hbSmall).foregroundStyle(Theme.ink2)
            Text("Notifications tell you when a question needs you.")
                .font(.hbSmall).foregroundStyle(Theme.ink2)
        } actions: {
            prioritySummary
            Button {
                PushManager.shared.requestAuthorization()
                onContinue()
            } label: {
                Text("Turn On Notifications")
            }
            .buttonStyle(FirstRunActionStyle())
            Button("Not now") {
                FirstRunNotificationPermission.deferPrompt()
                onContinue()
            }
            .frame(maxWidth: .infinity, minHeight: ControlMetric.minTap)
        }
    }

    private var prioritySummary: some View {
        VStack(spacing: Space.xs) {
            ForEach(HibossKit.MessagePriority.allCases, id: \.self) { priority in
                if priority != .critical { Divider() }
                let rule = PreferencesStore.defaultPushRule(for: priority)
                PriorityMenuLabel(priority: priority, summary: PushRulePresentation.summary(rule),
                                  showsMenuIndicator: false)
                    .font(.hbCaption)
            }
        }
        .hbCard()
    }
}

@MainActor
enum FirstRunNotificationPermission {
    private static let deferredKey = "hiboss.notificationPermissionDeferred"

    static var wasDeferred: Bool { UserDefaults.standard.bool(forKey: deferredKey) }

    static func deferPrompt() {
        UserDefaults.standard.set(true, forKey: deferredKey)
    }

    static func shouldShowContext() async -> Bool {
        guard !wasDeferred else { return false }
        let manager = PushManager.shared
        await manager.refreshPushMode()
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return PushManager.shouldPrompt(mode: manager.pushMode, status: status)
    }
}
