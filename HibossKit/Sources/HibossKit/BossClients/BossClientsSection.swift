// Native device rows with inventory state and confirmed revocation.
// Exports: BossClientsSection, embedded in macOS and iOS Settings forms.
// Dependencies: SwiftUI, BossClientsStore, and localized HibossKit strings.

import SwiftUI

public struct BossClientsSection: View {
    @StateObject private var store: BossClientsStore
    @State private var pendingRevocation: BossClient?
    @State private var showsConfirmation = false
    @State private var deviceLabel: String
    private let kind: BossClientKind
    private let activate: @MainActor (String) throws -> any BossClientsServing

    public init(
        api: any BossClientsServing, kind: BossClientKind, deviceLabel: String,
        activate: @escaping @MainActor (String) throws -> any BossClientsServing
    ) {
        _store = StateObject(wrappedValue: BossClientsStore(api: api))
        _deviceLabel = State(initialValue: deviceLabel)
        self.kind = kind
        self.activate = activate
    }

    public var body: some View {
        inventory
        .task { await store.load() }
        .alert(kitL("Revoke device?"), isPresented: $showsConfirmation,
               presenting: pendingRevocation) { client in
            Button(kitL("Cancel"), role: .cancel) { pendingRevocation = nil }
            Button(kitL("Revoke"), role: .destructive) {
                Task { await store.revoke(client) }
                pendingRevocation = nil
            }
        } message: { client in
            Text(verbatim: client.label) + Text(verbatim: "\n")
                + Text(kitL("This device will lose access and stop receiving push notifications."))
        }
    }

    private var inventory: some View {
        Section {
            if store.needsRegistration(kind: kind) { registrationCallout }
            if let notice = store.registrationNotice {
                Label(notice, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if store.isRefreshing && !store.hasLoaded {
                ProgressView(kitL("Loading devices…"))
            }
            if !store.hasLoaded, let error = store.error {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else if store.hasLoaded && store.clients.isEmpty {
                Text(kitL("No devices registered.")).foregroundStyle(.secondary)
            }
            ForEach(store.clients) { client in
                row(client)
            }
            Button { Task { await store.load() } } label: {
                HStack {
                    Text(kitL("Refresh devices"))
                    #if os(iOS)
                    NativeDelayedProgress(active: store.isRefreshing)
                        .accessibilityHidden(!store.isRefreshing)
                    #endif
                }
            }
                .disabled(store.isBusy)
                .accessibilityIdentifier("boss-clients-refresh")
        } header: {
            Text(kitL("Devices"))
        } footer: {
            Text(verbatim: store.hasLoaded ? store.error ?? " " : " ")
                .lineLimit(1).accessibilityHidden(store.error == nil)
        }
    }

    private var registrationCallout: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(kitL("This device is using a shared or legacy token"), systemImage: "info.circle")
                .font(.callout).foregroundStyle(.secondary)
            TextField(kitL("Device name"), text: $deviceLabel)
                .disabled(store.isBusy)
            Button(kitL("Register this device")) {
                Task { await store.register(kind: kind, label: deviceLabel, activate: activate) }
            }
            .disabled(store.isBusy || deviceLabel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func row(_ client: BossClient) -> some View {
        HStack(alignment: .top) {
            Image(systemName: client.kind.symbol)
                .foregroundStyle(.secondary)
                .accessibilityLabel(client.kind.localizedName)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: client.label).font(.headline)
                if let date = client.lastSeenDate {
                    (Text(kitL("Last seen")) + Text(verbatim: " ") + Text(date, style: .relative))
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text(kitL("Last seen: never")).font(.caption).foregroundStyle(.secondary)
                }
                badges(client)
            }
            Spacer()
            #if !os(macOS)
            revokeButton(client)
            #endif
        }
        #if os(macOS)
        .contentShape(Rectangle())
        .contextMenu { revokeButton(client) }
        #endif
    }

    @ViewBuilder
    private func revokeButton(_ client: BossClient) -> some View {
        if client.canRevoke {
            Button(kitL("Revoke"), role: .destructive) {
                pendingRevocation = client
                showsConfirmation = true
            }
            .buttonStyle(.borderless)
            .disabled(store.isBusy)
            .accessibilityIdentifier("boss-client-revoke-\(client.id.rawValue)")
            .accessibilityLabel(Text(kitL("Revoke")) + Text(verbatim: " ") + Text(verbatim: client.label))
        }
    }

    private func badges(_ client: BossClient) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { badgeLabels(client) }
            VStack(alignment: .leading) { badgeLabels(client) }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private func badgeLabels(_ client: BossClient) -> some View {
        if client.isCurrent { Label(kitL("This device"), systemImage: "checkmark.circle") }
        if client.revokedAt != nil { Label(kitL("Revoked"), systemImage: "nosign") }
        if client.hasPushDevice { Label(kitL("Push"), systemImage: "bell") }
        if client.hasSigningKey { Label(kitL("Signing key"), systemImage: "key") }
    }
}
