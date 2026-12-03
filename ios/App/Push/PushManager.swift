// Remote-notification authorization, category/action registration, and handling.
// Exports: PushManager — requests auth, registers the APNs token with the server,
// and turns notification actions (Approve/Reject/Reply) into boss-API replies.
// Dependencies: UserNotifications, UIKit, HibossKit, shared HiBossStore.

import HibossKit
import UIKit
import UserNotifications
import os

private let pushLog = Logger(subsystem: "ai.hiboss.app", category: "Push")

enum PushCategory {
    static let options = "HIBOSS_OPTIONS"
    static let message = "HIBOSS_MESSAGE"
    static let joinRequest = JoinRequestPush.category
    static let request = "HIBOSS_REQUEST"
}

struct PushPanelRequest: Hashable, Sendable {
    let panelID: String
    let requestID: String?

    nonisolated static func decode(from info: [AnyHashable: Any]) -> PushPanelRequest? {
        guard let panelID = info["panelId"] as? String,
            !panelID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            let requestID = info["requestId"] as? String,
            !requestID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        return PushPanelRequest(panelID: panelID, requestID: requestID)
    }
}

private enum PushNotificationRequest: Sendable {
    case panel(PushPanelRequest)
    case message(PushActionRequest)
}

enum PushAction {
    static let approve = "HIBOSS_APPROVE"
    static let reject = "HIBOSS_REJECT"
    static let reply = "HIBOSS_REPLY"
}

struct PushActionRequest: Sendable {
    let messageID: String
    let options: [String]
    let actionIdentifier: String
    let replyText: String?
}

/// Server-side device-registration state, surfaced in Settings so "Push:
/// Enabled" (OS auth) can't imply the device is actually reachable.
enum DeviceRegistration: Equatable {
    case idle, registering, registered, failed(String)
}

@MainActor
final class PushManager: NSObject, ObservableObject {
    static let shared = PushManager()

    @Published private(set) var registration: DeviceRegistration = .idle
    /// The connected server's push mode; nil until `/api/boss/me` answers.
    @Published private(set) var pushMode: PushMode?
    private let relay = PushRelayRegistrar()

    var environment: String {
        let profile = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        #if targetEnvironment(simulator)
        return PushEnvironment.resolve(profile: profile, isSimulator: true)
        #else
        return PushEnvironment.resolve(profile: profile, isSimulator: false)
        #endif
    }

    /// Wires the notification center delegate and registers actionable categories.
    func configure() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        let requestCategory = UNNotificationCategory(
            identifier: PushCategory.request, actions: [], intentIdentifiers: [], options: []
        )
        center.setNotificationCategories([
            optionsCategory(), messageCategory(), JoinRequestPush.notificationCategory(), requestCategory,
        ])
        Task { await registerIfAuthorized() }
    }

    private var isHoldingDemoRegistration: Bool {
        isDemoMode && (Int(ProcessInfo.processInfo.environment["HIBOSS_DEMO_PUSH_DELAY_MS"] ?? "") ?? 0) > 0
    }

    func holdDemoRegistration() async {
        guard isDemoMode else { return }
        let granted = try? await UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge])
        guard granted == true else { return }
        registration = .registering
        try? await DemoDelay.wait("PUSH")
    }

    /// Re-registers for APNs on every launch when already authorized, so a
    /// reinstall / restore / OS token rotation refreshes the server's token.
    /// The grant-time path in `requestAuthorization` only covers first consent.
    func registerIfAuthorized() async {
        if isHoldingDemoRegistration {
            await holdDemoRegistration()
            return
        }
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional || status == .ephemeral else {
            registration = .idle
            return
        }
        registration = .registering
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// Prompts for permission only when undetermined. An already-authorized user
    /// is re-registered by `configure()`'s `registerIfAuthorized`, so the connect
    /// path must not re-`requestAuthorization` — that double-registered every
    /// launch and flickered the Settings status Registered→Registering→Registered.
    /// A server that cannot push (`none`) never prompts.
    func promptIfNeeded() {
        Task {
            await refreshPushMode()
            let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            if Self.shouldPrompt(mode: pushMode, status: status) { requestAuthorization() }
        }
    }

    nonisolated static func shouldPrompt(mode: PushMode?, status: UNAuthorizationStatus) -> Bool {
        status == .notDetermined && mode != .unavailable
    }

    /// Reads the server's push mode; a demo takes `HIBOSS_DEMO_PUSH_MODE` and asks no server.
    func refreshPushMode() async {
        if isDemoMode {
            pushMode = PushMode(rawValue: ProcessInfo.processInfo.environment["HIBOSS_DEMO_PUSH_MODE"] ?? "")
            return
        }
        guard let api = HiBossStore.bossAPI(), let mode = try? await api.fetchPushMode() else { return }
        pushMode = mode
    }

    /// Sign-out: delete any relay registration at the relay and the server, then erase it.
    func signOut(api: HibossAPI?) {
        pushMode = nil
        registration = .idle
        guard !isDemoMode else { return }
        Task { await relay.unregister(api: api) }
    }

    /// Asks for alert/sound/badge permission and, if granted, registers for APNs.
    func requestAuthorization() {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, error in
            if let error { pushLog.error("auth error: \(error.localizedDescription)") }
            guard granted else { pushLog.info("notifications not granted"); return }
            Task { @MainActor in
                self.registration = .registering
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    /// APNs failed to hand us a token (no network, provisioning, etc.).
    func registrationFailed(_ error: Error) {
        guard !isHoldingDemoRegistration else { return }
        registration = .failed(error.localizedDescription)
    }

    /// Called from the app delegate with the raw APNs token; forwards it to the server.
    func register(deviceToken: Data) {
        guard !isHoldingDemoRegistration else { return }
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        guard let bundleId = Bundle.main.bundleIdentifier, let api = HiBossStore.bossAPI() else {
            pushLog.info("skipping token registration — not configured")
            registration = .failed(String(localized: "Not connected to a server"))
            return
        }
        registration = .registering
        Task {
            let outcome = await PushRoute.register(token: hex, bundleId: bundleId, environment: environment,
                                                   api: api, relay: relay)
            if let mode = outcome.mode { pushMode = mode }
            registration = outcome.registration
            relay.scheduleRetry(at: outcome.retryAt) { self.register(deviceToken: deviceToken) }
        }
    }

    private func optionsCategory() -> UNNotificationCategory {
        let approve = UNNotificationAction(
            identifier: PushAction.approve, title: String(localized: "Approve"), options: [.foreground])
        let reject = UNNotificationAction(
            identifier: PushAction.reject, title: String(localized: "Reject"), options: [.destructive])
        let reply = UNTextInputNotificationAction(
            identifier: PushAction.reply, title: String(localized: "Reply…"), options: [],
            textInputButtonTitle: String(localized: "Send"),
            textInputPlaceholder: String(localized: "Type a reply")
        )
        return UNNotificationCategory(
            identifier: PushCategory.options, actions: [approve, reject, reply],
            intentIdentifiers: [], options: []
        )
    }

    private func messageCategory() -> UNNotificationCategory {
        let reply = UNTextInputNotificationAction(
            identifier: PushAction.reply, title: String(localized: "Reply…"), options: [],
            textInputButtonTitle: String(localized: "Send"),
            textInputPlaceholder: String(localized: "Type a reply")
        )
        return UNNotificationCategory(
            identifier: PushCategory.message, actions: [reply],
            intentIdentifiers: [], options: []
        )
    }
}

extension PushManager: UNUserNotificationCenterDelegate {
    // These delegate methods use the completion-handler form on purpose: with the
    // `async` form the ObjC bridge fires UIKit's completion on a cooperative
    // background thread, and UIKit asserts main-thread there (NSInternalInconsistency
    // → SIGABRT on every notification tap). Always complete on the main thread.

    // Show banners even while the app is foregrounded.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler:
            @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        DispatchQueue.main.async { completionHandler([.banner, .sound, .list]) }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let joinRequestID = JoinRequestPush.requestID(
            userInfo: response.notification.request.content.userInfo,
            actionIdentifier: response.actionIdentifier
        )
        let request = joinRequestID == nil ? Self.actionRequest(from: response) : nil
        Task { @MainActor in
            if let joinRequestID { AppRouter.shared.openJoinRequest(id: joinRequestID) }
            switch request {
            case .panel(let panel): AppRouter.shared.open(panel: panel)
            case .message(let message): await PushManager.shared.handle(message)
            case nil: break
            }
            completionHandler()
        }
    }

    private nonisolated static func actionRequest(from response: UNNotificationResponse)
        -> PushNotificationRequest?
    {
        let content = response.notification.request.content
        let info = content.userInfo
        if content.categoryIdentifier == PushCategory.request
            || info["category"] as? String == PushCategory.request
        {
            guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
                  let panel = PushPanelRequest.decode(from: info) else { return nil }
            return .panel(panel)
        }
        guard let messageID = info["messageId"] as? String else { return nil }
        return .message(PushActionRequest(
            messageID: messageID,
            options: info["options"] as? [String] ?? [],
            actionIdentifier: response.actionIdentifier,
            replyText: (response as? UNTextInputNotificationResponse)?.userText
        ))
    }

    func handle(_ request: PushActionRequest) async {
        let choice: String?
        switch request.actionIdentifier {
        case PushAction.approve: choice = request.options.first
        case PushAction.reject: choice = request.options.count > 1 ? request.options[1] : nil
        case PushAction.reply: choice = request.replyText
        case UNNotificationDefaultActionIdentifier:
            AppRouter.shared.open(messageID: request.messageID)
            return
        default: choice = nil
        }
        guard let choice, !choice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        if let api = HiBossStore.replyAPI() {
            let id = MessageID(rawValue: request.messageID)
            let outcome = await DecisionReplyGate.shared.submit(choice, to: id, via: api,
                onAuthorizationFailure: { AccountAuthorization.shared.reject($0) })
            pushLog.info("notification action for \(request.messageID): \(String(describing: outcome))")
        }
    }
}
