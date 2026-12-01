// Reads pending join requests on connect and activation and surfaces them in the menu bar and notifications.
// Exports: AppDelegate join-request wiring (read lifecycle, notifications, status menu item).
// Dependencies: AppKit, Combine, HibossKit JoinRequestsModel, and JoinRequestNotifier.

import AppKit
import Combine
import HibossKit

extension AppDelegate {
    /// Reads once per connection and on each activation; the 30 s poll runs only while the Devices
    /// pane or a review window is on screen. A 403 ends polling until reconnect.
    func observeJoinRequests() {
        let notifier = JoinRequestNotifier(center: notificationCenter) { [notifications] in
            await notifications.prepareAuthorization()
            return notifications.authorization == .authorized || notifications.authorization == .provisional
        }
        // `didLoad` is set on every successful load, before new requests are announced.
        joinRequests.$didLoad
            .filter { $0 }
            .sink { [weak self] _ in
                guard let self else { return }
                reviews.loaded(pending: joinRequests.requests.map(\.id))
            }
            .store(in: &cancellables)
        joinRequests.onNewRequests = { [weak self] requests in
            for request in requests { self?.openReview(request.id, automatic: true) }
            Task { await notifier.announce(requests) }
        }
        flow.$connectionState
            .map { $0 == .connected }
            .removeDuplicates()
            .sink { [weak self] isConnected in self?.setJoinRequestPolling(isConnected) }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in self?.refreshJoinRequestsOnActivation() }
            .store(in: &cancellables)
        joinRequests.$requests
            .map { $0.map(\.id) }
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor in self?.refreshStatusMenu() }
            }
            .store(in: &cancellables)
    }

    func deviceRequestsMenuItem() -> NSMenuItem {
        let count = joinRequests.pendingCount
        let item = menuItem(L("Device Requests"), action: #selector(showDeviceRequests))
        item.badge = count > 0 ? NSMenuItemBadge(count: count) : nil
        if count > 0 {
            let submenu = NSMenu()
            for request in joinRequests.requests {
                let row = menuItem(request.deviceLabel, action: #selector(reviewMenuItem(_:)))
                row.representedObject = request.id
                submenu.addItem(row)
            }
            item.submenu = submenu
        }
        return item
    }

    func openReview(_ id: String) {
        openReview(id, automatic: false)
    }

    func openReview(_ id: String, automatic: Bool) {
        reviews.present(id, automatic: automatic, model: joinRequests)
    }

    @objc private func reviewMenuItem(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { openReview(id) }
    }

    private func setJoinRequestPolling(_ isConnected: Bool) {
        joinRequestPolling?.cancel()
        joinRequestPolling = isConnected ? Task { [joinRequests] in await joinRequests.poll() } : nil
    }

    private func refreshJoinRequestsOnActivation() {
        guard joinRequestPolling != nil, !joinRequests.isForbidden else { return }
        Task { [joinRequests] in await joinRequests.refresh() }
    }

    @objc private func showDeviceRequests() {
        pairingLinks.devicesRequest = UUID()
        pairingLinks.showSettings()
    }
}
