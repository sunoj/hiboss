// Manages public links for one saved item. Newly issued URLs stay in memory for copying.
// Dependencies: HibossKit BoxShareServing and the native clipboard and sharing sheet.

import HibossKit
import SwiftUI

struct BoxShareLinksView: View {
    let itemID: String
    let api: any BoxShareServing
    @State private var links: [BoxShareRecord] = []
    @ObservedObject var store: BoxStore
    @State private var hours = 7 * 24
    @State private var busy = false
    @State private var loaded = false
    @State private var failure: String?
    @State private var revoking: BoxShareRecord?
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Anyone with the link can view this item until it expires or is revoked.")
                        .foregroundStyle(.secondary)
                    Picker("Expires", selection: $hours) {
                        ForEach([1, 24, 7 * 24, 30 * 24], id: \.self) { hours in
                            Text(verbatim: durationLabel(hours)).tag(hours)
                        }
                    }
                    Button("Create link") { Task { await create() } }
                        .accessibilityIdentifier("box-share-create")
                }
                if !loaded && busy { ProgressView() }
                if let failure {
                    Text(verbatim: failure).foregroundStyle(.secondary)
                    Button("Retry") { Task { await refresh() } }
                }
                TimelineView(.periodic(from: .now, by: 60)) { clock in
                    ForEach(links.filter { active($0, at: clock.date) }) { link in
                        linkRow(link)
                    }
                }
            }
            .disabled(busy)
            .navigationTitle("Public link")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { SheetCloseItem { dismiss() } }
            .confirmationDialog("Revoke link?", isPresented: Binding(
                get: { revoking != nil }, set: { if !$0 { revoking = nil } }
            ), presenting: revoking) { link in
                Button("Revoke link", role: .destructive) { Task { await revoke(link) } }
                Button("Cancel", role: .cancel) {}
            }
        }
        .task { await refresh() }
        .onChange(of: phase) { _, next in if next == .active { Task { await refresh() } } }
    }

    private func durationLabel(_ hours: Int) -> String {
        let components = hours < 24 ? DateComponents(hour: hours) : DateComponents(day: hours / 24)
        return DateComponentsFormatter.localizedString(from: components, unitsStyle: .full) ?? hours.formatted()
    }

    private func linkRow(_ link: BoxShareRecord) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let date = ISOTimestamp.date(from: link.expiresAt) {
                LabeledContent("Expires") { Text(date, format: .dateTime.month().day().hour().minute()) }
            }
            if let url = store.shareURLs[itemID]?[link.id] {
                Text(verbatim: url.absoluteString).font(.footnote).textSelection(.enabled)
                    .accessibilityIdentifier("box-share-url")
                HStack {
                    Button("Copy") { UIPasteboard.general.url = url }
                    ShareLink(item: url)
                }.buttonStyle(.borderless)
            }
            Button("Revoke link", role: .destructive) { revoking = link }
                .buttonStyle(.borderless)
        }
    }

    private func active(_ link: BoxShareRecord, at date: Date) -> Bool {
        link.active && (ISOTimestamp.date(from: link.expiresAt) ?? .distantPast) > date
    }

    private func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            links = try await api.boxShareLinks(itemID: itemID)
            store.shareURLs[itemID] = store.shareURLs[itemID]?.filter { id, _ in
                links.contains { $0.id == id && active($0, at: .now) }
            }
            failure = nil
            loaded = true
        } catch { failure = error.localizedDescription }
    }

    private func create() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let link = try await api.createBoxShareLink(itemID: itemID, ttlSeconds: hours * 3600)
            links.insert(.init(id: link.id, expiresAt: link.expiresAt, active: true), at: 0)
            store.shareURLs[itemID, default: [:]][link.id] = link.url
            failure = nil
        } catch { failure = error.localizedDescription }
    }

    private func revoke(_ link: BoxShareRecord) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            try await api.revokeBoxShareLink(id: link.id)
            links.removeAll { $0.id == link.id }
            store.shareURLs[itemID]?[link.id] = nil
            failure = nil
        } catch { failure = error.localizedDescription }
    }
}
