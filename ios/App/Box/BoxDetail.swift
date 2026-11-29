// Unified Box detail with preview, metadata, note editing and confirmed deletion.
// Exports BoxDetail and BoxMediaWait; file previews return to their owning detail.
// Dependencies: SwiftUI, QuickLook, HibossKit and MediaViewer.

import HibossKit
import QuickLook
import SwiftUI
import UIKit

struct BoxDetail: View {
    let original: BoxItem
    @ObservedObject var store: BoxStore
    @ObservedObject var media: BoxMediaStore
    var onDeleted: (() -> Void)?
    @State private var previewURL: URL?
    @State private var shareURL: URL?
    @State private var sharing = false
    @State private var managesLinks = false
    @State private var openedMedia: MediaSession?
    @State private var pendingDelete: BoxItem?
    @State private var viewerDelete: BoxItem?
    @State private var editing = false
    @State private var choosingCollection = false
    @State private var openingError = false
    @State private var unreadableFile = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var item: BoxItem { store.items.first { $0.id == original.id } ?? original }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                preview
                if item.kind != .text && item.boxTitle != item.url {
                    Text(verbatim: item.boxTitle).font(.title2).textSelection(.enabled)
                }
                if let note = item.note, !note.isEmpty, note != item.boxTitle {
                    Text(verbatim: note).textSelection(.enabled).foregroundStyle(Theme.ink2)
                }
                information
                BoxOrganizationError(store: store)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding()
        }
        .accessibilityIdentifier("box-detail")
        .navigationTitle("")
        .toolbar {
            if store.api is any BoxShareServing {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Public link", systemImage: "link") { managesLinks = true }
                        .accessibilityIdentifier("box-public-links")
                }
            }
        }
        .sheet(isPresented: $managesLinks) {
            if let api = store.api as? any BoxShareServing {
                BoxShareLinksView(itemID: item.id, api: api, store: store)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack(spacing: 0) { actions }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
                .background(.bar)
        }
        .alert("Couldn't open link", isPresented: $openingError) {
            Button("OK", role: .cancel) {}
        }
        .task {
            await media.load(item)
            await store.loadCollections()
        }
        .quickLookPreview($previewURL)
        .closesOnRouteTakeover {
            previewURL = nil
            openedMedia = nil
            shareURL = nil
            sharing = false
            managesLinks = false
            choosingCollection = false
            editing = false
            pendingDelete = nil
            viewerDelete = nil
        }
        .fullScreenCover(item: $openedMedia) { session in
            MediaViewer(items: session.items, startIndex: session.index, itemActions: viewerActions)
                .modifier(BoxDeleteConfirmation(item: $viewerDelete, store: store, media: media,
                                                onDeleted: {
                                                    openedMedia = nil
                                                    finishDeletion()
                                                }))
        }
        .sheet(isPresented: Binding(
            get: { shareURL != nil }, set: { if !$0 { shareURL = nil } }
        )) {
            if let shareURL { BoxShareSheet(items: [shareURL]) }
        }
        .sheet(isPresented: $sharing) { BoxShareDestination(item: item, media: media) }
        .sheet(isPresented: $choosingCollection) { BoxCollectionSheet(original: item, store: store) }
        .sheet(isPresented: $editing) { BoxNoteEditor(item: item, store: store) }
        .modifier(BoxDeleteConfirmation(item: $pendingDelete, store: store, media: media,
                                        onDeleted: finishDeletion))
    }

    private func finishDeletion() {
        if let onDeleted { onDeleted() } else { dismiss() }
    }

    @ViewBuilder private var preview: some View {
        switch item.kind {
        case .image, .video:
            if let resource = media.resources[item.id] {
                Button {
                    openedMedia = MediaSession(items: [MediaItem(
                        url: resource.url, kind: item.kind == .video ? .video : .image,
                        title: item.boxTitle, caption: item.note)], index: 0)
                } label: {
                    BoxThumbnail(item: item, media: media).frame(height: 220)
                }.buttonStyle(.plain).accessibilityLabel("Open media")
            } else { BoxMediaWait(item: item, media: media) }
        case .text:
            Text(verbatim: item.text ?? "").textSelection(.enabled)
                .padding().frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
        case .link:
            Button(action: openLink) {
                Label { Text(verbatim: item.url ?? "").foregroundStyle(Theme.link) } icon: {
                    Image(systemName: "globe")
                }.padding().frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
            }.buttonStyle(.plain).accessibilityLabel("Open")
                .accessibilityValue(Text(verbatim: item.url ?? ""))
        case .file:
            BoxFilePreview(item: item, media: media, open: openFile, unreadable: $unreadableFile)
        }
    }

    private var information: some View {
        GroupBox("Information") {
            VStack(alignment: .leading, spacing: 12) {
                LabeledContent("Author") { Text(verbatim: item.authorLabel) }
                if !item.collectionIDs.isEmpty {
                    LabeledContent("Collection") {
                        Text(verbatim: store.collections.filter { item.collectionIDs.contains($0.id) }
                            .map(\.name).formatted(.list(type: .and)))
                    }.accessibilityIdentifier("box-detail-collections")
                }
                if let project = item.project, !project.isEmpty {
                    LabeledContent("Project") { Text(verbatim: project) }
                }
                if !item.tags.isEmpty {
                    LabeledContent("Tags") { Text(verbatim: item.tags.formatted(.list(type: .and))) }
                }
                LabeledContent("Format and size") {
                    Text(verbatim: [item.formatLabel, item.sizeLabel]
                        .compactMap { $0 }.joined(separator: " · "))
                }
                if let date = ISOTimestamp.date(from: item.createdAt) {
                    LabeledContent("Added") {
                        RecordedTimeText(date: date)
                    }
                }
            }.font(.callout)
        }.accessibilityElement(children: .contain)
            .accessibilityIdentifier("box-detail-information")
    }

    private var actions: some View {
        Group {
            BoxLikeButton(item: item, store: store)
            Button("Share", systemImage: "square.and.arrow.up") { sharing = true }
                .accessibilityIdentifier("box-detail-share")
                .disabled(([.image, .video, .file].contains(item.kind)
                    && media.resources[item.id] == nil) || unreadableFile)
            Button("Add to Collection…", systemImage: "rectangle.stack") { choosingCollection = true }
            Button("Copy", systemImage: "doc.on.doc") { item.copyContent(media: media) }
                .disabled(item.hasMedia && media.resources[item.id] == nil)
            Button("Edit note", systemImage: "square.and.pencil") { editing = true }
            Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = item }
                .disabled(store.deleting.contains(item.id))
            if store.deleting.contains(item.id) {
                PendingStateView(title: String(localized: "Deleting item…"))
            }
        }.labelStyle(.iconOnly)
    }

    private var viewerActions: MediaItemActions {
        MediaItemActions(metadata: { _ in item.authorLabel + " · " + (item.relativeTime ?? "") },
                         copy: { _ in item.copyContent(media: media) },
                         info: { _ in openedMedia = nil }, delete: { _ in viewerDelete = item },
                         likeContent: { _ in AnyView(BoxLikeButton(item: item, store: store)) },
                         errorContent: { AnyView(BoxOrganizationError(store: store)) })
    }

    private func openLink() {
        guard let url = item.url.flatMap(URL.init(string:)),
              ["https", "http"].contains(url.scheme?.lowercased() ?? "") else {
            openingError = true
            return
        }
        openURL(url) { openingError = !($0) }
    }

    private func openFile(_ url: URL) {
        if let kind = MediaFileKind.kind(filename: url.lastPathComponent, contentType: item.mediaType) {
            openedMedia = MediaSession(items: [MediaItem(url: url, kind: kind,
                                                       title: item.boxTitle, caption: item.note)], index: 0)
        } else if QLPreviewController.canPreview(url as NSURL) { previewURL = url }
        else { shareURL = url }
    }
}

struct BoxMediaWait: View {
    let item: BoxItem
    @ObservedObject var media: BoxMediaStore

    var body: some View {
        if let error = media.errors[item.id] {
            ContentUnavailableView {
                Label("Media unavailable", systemImage: "photo.badge.exclamationmark")
            } description: { Text(verbatim: error) } actions: {
                RetryButton { await media.retry(item) }
            }
        } else {
            PendingStateView(
                title: String(localized: "Loading Box media…"), onRetry: { await media.retry(item) }
            )
        }
    }
}
