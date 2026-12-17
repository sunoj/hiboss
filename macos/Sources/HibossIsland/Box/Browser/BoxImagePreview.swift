// In-app Box image preview using the authenticated original file rather than its thumbnail.
// Exports: BoxImagePreview, the shared ImagePreview fed by BoxBrowserMedia, shown as a sheet.
// Dependencies: SwiftUI, HibossKit BoxItem and BoxBrowserMedia's authenticated download cache.

import HibossKit
import SwiftUI

struct BoxImagePreview: View {
    let item: BoxItem
    @ObservedObject var media: BoxBrowserMedia
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ImagePreview(title: item.text ?? L("Image"), identifier: "box", source: original) { dismiss() }
            .frame(maxWidth: 1200, maxHeight: 900)
    }

    private func original(reload: Bool) async throws -> URL {
        // A retry downloads again: the cached original may be the copy that failed to decode.
        if let url = await (reload ? media.reload(item) : media.load(item)) { return url }
        throw ImagePreviewFailure(message: media.errors[item.id] ?? L("Couldn't open this item."))
    }
}
