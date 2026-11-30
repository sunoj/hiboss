// Deep-link router: carries a tapped notification's message or join request into the UI.
// Exports: AppRouter.shared, JoinRequestTarget and closesOnRouteTakeover for presenters.
// Dependencies: SwiftUI, Combine, HibossKit MessageID and PushPanelRequest.

import Combine
import HibossKit
import SwiftUI

struct JoinRequestTarget: Identifiable, Equatable, Sendable {
    let id: String
}

/// A Mac's sign-in QR code opened from outside the app (the Camera, a link).
struct MacSigninTarget: Identifiable, Equatable, Sendable {
    let link: String
    var id: String { link }
}

struct PendingMessageRoute: Equatable, Sendable {
    let messageID: MessageID
}

@MainActor
final class AppRouter: ObservableObject {
    static let shared = AppRouter()

    /// Set when a notification is tapped; the shell routes to this message.
    @Published private(set) var pendingMessage: PendingMessageRoute?
    @Published private(set) var pendingPanel: PushPanelRequest?

    /// Set when a join-request push is tapped; the shell opens its approval sheet.
    @Published private(set) var pendingJoinRequest: JoinRequestTarget?

    /// Set when a hiboss://signin link opens the app; the shell opens Sign in a Mac with it.
    @Published private(set) var pendingMacSignin: MacSigninTarget?

    var pendingMessageID: MessageID? { pendingMessage?.messageID }

    /// Fires when a tapped notification takes over the screen. A sheet or full-screen cover
    /// stays above the tab bar, so every presenter closes its own (`closesOnRouteTakeover`).
    let takeover = PassthroughSubject<Void, Never>()

    private init() {}

    func open(panel: PushPanelRequest) {
        takeover.send()
        pendingPanel = panel
    }

    func finishOpening(_ panel: PushPanelRequest) {
        guard pendingPanel == panel else { return }
        pendingPanel = nil
    }

    func open(messageID: String) {
        let id = MessageID(rawValue: messageID)
        takeover.send()
        pendingMessage = PendingMessageRoute(messageID: id)
    }

    func openJoinRequest(id: String) {
        takeover.send()
        pendingJoinRequest = JoinRequestTarget(id: id)
    }

    /// Routes a link the app was opened with; false when it is not one the router handles.
    @discardableResult
    func open(url: URL) -> Bool {
        // Only a well-formed sign-in link takes over the screen; anything else closes nothing.
        guard case .success = SigninLink.parse(url.absoluteString) else { return false }
        takeover.send()
        pendingMacSignin = MacSigninTarget(link: url.absoluteString)
        return true
    }

    /// Hands the pending Mac sign-in to the caller exactly once.
    func takeMacSignin() -> MacSigninTarget? {
        defer { pendingMacSignin = nil }
        return pendingMacSignin
    }

    /// Hands the pending join request to the caller exactly once.
    func takeJoinRequest() -> JoinRequestTarget? {
        defer { pendingJoinRequest = nil }
        return pendingJoinRequest
    }

    func finishOpening(_ messageID: MessageID) {
        guard pendingMessage?.messageID == messageID else { return }
        pendingMessage = nil
    }
}

extension View {
    /// Closes this view's sheet or cover when a notification route takes over the screen.
    @MainActor func closesOnRouteTakeover(_ close: @escaping () -> Void) -> some View {
        onReceive(AppRouter.shared.takeover) { close() }
    }
}
