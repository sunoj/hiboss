// Loads collection covers by ID, including items outside the browser's loaded pages.
// Uses the existing authenticated item and media API, with an explicit retry on failure.
import HibossKit
import SwiftUI

struct BoxCollectionCover: View {
    let id: String
    let api: (any BoxServing)?
    @ObservedObject var media: BoxMediaStore
    var symbolOnly = false
    @State private var item: BoxItem?
    @State private var error: String?
    @State private var retry = 0

    var body: some View {
        Group {
            if let item { BoxThumbnail(item: item, media: media, symbolOnly: symbolOnly) }
            else if let error {
                VStack {
                    Text(verbatim: error).font(.caption)
                    RetryButton { retry += 1 }
                }
            } else { ProgressView().accessibilityLabel("Loading Box media…") }
        }
        .task(id: id + String(retry)) {
            guard let api = api as? any BoxCollectionServing else { return }
            do {
                item = try await api.boxItem(id: id)
                error = nil
            } catch { self.error = error.localizedDescription }
        }
    }
}


struct BoxCollectionMosaic: View {
    let collection: BoxCollection
    @ObservedObject var store: BoxStore
    @ObservedObject var media: BoxMediaStore

    private var members: [BoxItem] {
        Array(store.items.filter { $0.collectionIDs.contains(collection.id) && $0.id != collection.coverItemID }
            .prefix(collection.coverItemID == nil ? 4 : 3))
    }

    private var ids: [String] { [collection.coverItemID].compactMap { $0 } + members.map(\.id) }

    var body: some View {
        let ids = ids
        if ids.isEmpty {
            Image(systemName: "rectangle.stack").foregroundStyle(Theme.ink2)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.surface2)
        } else {
            GeometryReader { proxy in
                let columns = min(ids.count, 2)
                let rows = (ids.count + columns - 1) / columns
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: columns), spacing: 2) {
                    ForEach(ids, id: \.self) { id in
                        Group {
                            if let item = store.items.first(where: { $0.id == id }) {
                                BoxThumbnail(item: item, media: media, symbolOnly: rows > 1)
                            } else {
                                BoxCollectionCover(id: id, api: store.api, media: media,
                                                   symbolOnly: rows > 1)
                            }
                        }
                        .frame(height: (proxy.size.height - CGFloat(rows - 1) * 2) / CGFloat(rows))
                        .clipped()
                    }
                }
            }
        }
    }
}
