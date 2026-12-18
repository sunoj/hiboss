// Receives the notifications and Live Activities the boss taps on the Watch and hands them to the
// app as the newest opening. Exports WatchAppDelegate.
// Dependencies: WatchKit, UserNotifications, Observation, os, WatchOpening.

import Foundation
import Observation
import os
import UserNotifications
import WatchKit

private let openLog = Logger(subsystem: "ai.hiboss.app.watchkitapp", category: "Open")

@MainActor
@Observable
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// The newest notification or Live Activity tap; a new serial each time, so a repeat reopens.
    private(set) var opened: Opened?

    struct Opened: Equatable {
        let opening: WatchOpening
        let serial = UUID()
    }

    /// Set before the first scene, so the tap that launched the app is delivered here.
    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
    }

    /// How watchOS names a Live Activity launch is not documented; the log records what arrives.
    func handle(_ userActivity: NSUserActivity) {
        openLog.info("activity \(userActivity.activityType, privacy: .public) url=\(userActivity.webpageURL != nil)")
        if let url = userActivity.webpageURL { open(url) }
    }

    func open(_ url: URL) {
        guard let opening = WatchOpening.link(url) else {
            return openLog.info("unhandled link \(url.scheme ?? "-", privacy: .public)://\(url.host ?? "-", privacy: .public)")
        }
        opened = Opened(opening: opening)
    }

    fileprivate func open(_ opening: WatchOpening) {
        opened = Opened(opening: opening)
    }
}

// Completion-handler form, nonisolated: the system calls these off the main thread, and a
// main-actor closure here would stop the app on Swift's isolation check.
extension WatchAppDelegate: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let opening = WatchOpening.notification(
            response.notification.request.content, action: response.actionIdentifier,
            date: response.notification.date)
        openLog.info("notification \(response.actionIdentifier, privacy: .public) opens=\(opening != nil)")
        if let opening { Task { @MainActor in self.open(opening) } }
        completionHandler()
    }

    /// A notification arriving while the app is open still shows.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
