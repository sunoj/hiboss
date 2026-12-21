// Native Image (catalog v4): a Box item loaded through the boss's own Box access. The app injects
// the loader; without one, or when loading fails, the alt text stands in its place.
// Exports: PanelBoxImageLoading, PanelBoxImageProvider, EnvironmentValues.panelBoxImages and PanelNativeImage.
// Dependencies: SwiftUI, ImageIO, HibossAPI's Box media request and PanelDisplayStyle.

import ImageIO
import SwiftUI

/// Loads a Box item's media bytes for the signed-in boss.
public protocol PanelBoxImageLoading: Sendable {
    func boxImageData(id: String) async throws -> Data
}

extension HibossAPI: PanelBoxImageLoading {
    public func boxImageData(id: String) async throws -> Data {
        try await validatedData(for: boxMediaRequest(id: id))
    }
}

/// Resolves the signed-in client at load time, so a changed account loads with its own access.
public struct PanelBoxImageProvider: PanelBoxImageLoading {
    private let client: @MainActor @Sendable () -> (any PanelBoxImageLoading)?

    public init(_ client: @escaping @MainActor @Sendable () -> (any PanelBoxImageLoading)?) { self.client = client }

    public func boxImageData(id: String) async throws -> Data {
        guard let loader = await client() else { throw URLError(.userAuthenticationRequired) }
        return try await loader.boxImageData(id: id)
    }
}

public extension EnvironmentValues {
    /// Box images in panels and message cards; nil shows each image's alt text.
    @Entry var panelBoxImages: (any PanelBoxImageLoading)? = nil
}

/// Decoded images by Box id, so scrolling back does not download again.
@MainActor
enum PanelBoxImageCache {
    private static let images: NSCache<NSString, CGImageBox> = {
        let cache = NSCache<NSString, CGImageBox>()
        cache.totalCostLimit = 48 * 1024 * 1024
        return cache
    }()

    final class CGImageBox { let image: CGImage; init(_ image: CGImage) { self.image = image } }

    static func image(_ id: String) -> CGImage? { images.object(forKey: id as NSString)?.image }

    static func store(_ image: CGImage, id: String) {
        images.setObject(CGImageBox(image), forKey: id as NSString, cost: image.bytesPerRow * image.height)
    }

    /// The first frame, downsampled to at most `maxPixels` on its long side.
    nonisolated static func decode(_ data: Data, maxPixels: Int = 2048) -> CGImage? {
        guard data.count <= 25 * 1024 * 1024,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

struct PanelNativeImage: View {
    let boxID: String?
    let alt: String
    let caption: String?
    let fill: Bool
    @Environment(\.panelBoxImages) private var loader
    @State private var image: CGImage?
    @State private var failed = false
    @State private var opened = false

    init(boxID: String?, alt: String, caption: String?, fill: Bool) {
        self.boxID = boxID
        self.alt = alt
        self.caption = caption
        self.fill = fill
        _image = State(initialValue: boxID.flatMap(PanelBoxImageCache.image))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content
            if let caption { Text(verbatim: caption).font(PanelStyle.caption).foregroundStyle(.secondary) }
        }
        .task(id: boxID) { await load() }
        #if os(iOS)
        .fullScreenCover(isPresented: $opened) { PanelImageViewer(image: image, alt: alt) }
        #else
        .sheet(isPresented: $opened) { PanelImageViewer(image: image, alt: alt).frame(minWidth: 640, minHeight: 480) }
        #endif
    }

    @ViewBuilder private var content: some View {
        if let image {
            Button { opened = true } label: {
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
                    .frame(maxWidth: .infinity, maxHeight: 420)
                    .clipShape(RoundedRectangle(cornerRadius: PanelStyle.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: PanelStyle.radius, style: .continuous).strokeBorder(PanelStyle.hairline))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(alt)
            .accessibilityHint(kitL("Opens the image"))
        } else {
            Label { Text(verbatim: alt).font(PanelStyle.caption) } icon: {
                if failed || loader == nil || boxID == nil { Image(systemName: "photo") } else { ProgressView().controlSize(.small) }
            }
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 96)
            .panelFigure()
            .accessibilityElement(children: .combine)
        }
    }

    private func load() async {
        guard let boxID, let loader else { return }
        if let cached = PanelBoxImageCache.image(boxID) { image = cached; return }
        do {
            let data = try await loader.boxImageData(id: boxID)
            guard let decoded = await Task.detached(priority: .userInitiated, operation: { PanelBoxImageCache.decode(data) }).value
            else { failed = true; return }
            PanelBoxImageCache.store(decoded, id: boxID)
            image = decoded
        } catch {
            failed = true
        }
    }
}

private struct PanelImageViewer: View {
    let image: CGImage?
    let alt: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFit().accessibilityLabel(alt)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.body.weight(.semibold)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain).padding(8)
            .accessibilityLabel(kitL("Close"))
        }
    }
}
