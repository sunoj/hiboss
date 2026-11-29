// Presents a Box list beside the selected item's detail when both fit.
// Collection lists supply their own store so edits and deletions update the visible grid.

import HibossKit
import SwiftUI

struct BoxColumnActions {
    let selectedID: String?
    let select: (BoxItem, BoxStore, BoxMediaStore) -> Void
    let update: ([BoxItem], BoxStore, BoxMediaStore) -> Void
}

extension EnvironmentValues {
    @Entry var boxColumnActions: BoxColumnActions? = nil
}

struct BoxColumns: View {
    let api: (any BoxServing)?
    let listWidth: CGFloat?
    @State private var selection: Selection?

    private struct Selection {
        let item: BoxItem
        let store: BoxStore
        let media: BoxMediaStore
        let explicit: Bool
    }

    var body: some View {
        TwoColumnSplit(listWidth: listWidth) {
            NavigationStack {
                BoxListView(api: api)
                    .hbReadableWidth()
                    .listColumnIgnoresRail()
                    .navigationTitle("Box")
                    .navigationDestination(isPresented: compactDetail) { detail }
            }
            .environment(\.boxColumnActions, listWidth == nil ? nil : actions)
        } detail: {
            NavigationStack { detail }
        }
    }

    private var actions: BoxColumnActions {
        BoxColumnActions(selectedID: selection?.item.id, select: { item, store, media in
            selection = Selection(item: item, store: store, media: media, explicit: true)
        }, update: synchronize)
    }

    private func synchronize(_ items: [BoxItem], store: BoxStore, media: BoxMediaStore) {
        guard store.didLoad else { return }
        if let old = selection, old.store.collectionID == store.collectionID,
           let item = items.first(where: { $0.id == old.item.id }) {
            if old.store !== store || old.item != item {
                selection = Selection(item: item, store: store, media: media, explicit: old.explicit)
            }
        } else {
            selection = items.first.map { Selection(item: $0, store: store, media: media, explicit: false) }
        }
    }

    private var compactDetail: Binding<Bool> {
        Binding(get: { listWidth == nil && selection?.explicit == true },
                set: { if !$0 && listWidth == nil { selection = nil } })
    }

    @ViewBuilder private var detail: some View {
        if let selection {
            BoxDetail(original: selection.item, store: selection.store, media: selection.media,
                      onDeleted: { if listWidth == nil { self.selection = nil } })
                .id(selection.item.id)
        } else {
            ContentUnavailableView("Your Box is empty", systemImage: "archivebox")
        }
    }
}
