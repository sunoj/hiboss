// Renders the Progress tab icon with a subtle blue unread dot when new posts exist.
// Exports: ProgressTabIcon and ProgressTabLabel for RootTabView.
// Dependencies: SwiftUI, UIKit.

import HibossKit
import SwiftUI
import UIKit

@MainActor
enum ProgressTabIcon {
    static let symbolName = "calendar.day.timeline.leading"
    private static let dotDiameter: CGFloat = 7
    private static let haloPadding: CGFloat = 1.5
    private static let symbolConfig = UIImage.SymbolConfiguration(pointSize: 19.5, weight: .semibold)

    private static let lightUnread = renderUnread(style: .light)
    private static let darkUnread = renderUnread(style: .dark)

    static func unreadImage(for colorScheme: ColorScheme) -> UIImage {
        colorScheme == .dark ? darkUnread : lightUnread
    }

    static func renderUnread(style: UIUserInterfaceStyle) -> UIImage {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let baseTint: UIColor
        if #available(iOS 26.0, *) {
            baseTint = .label
        } else {
            baseTint = .secondaryLabel
        }
        let baseSymbol = UIImage(systemName: symbolName, withConfiguration: symbolConfig)?
            .withTintColor(baseTint.resolvedColor(with: traits), renderingMode: .alwaysOriginal)
        let symbolSize = baseSymbol?.size ?? CGSize(width: 24, height: 22)
        let padRight: CGFloat = 4
        let padTop: CGFloat = 2
        let canvas = CGSize(width: symbolSize.width + padRight * 2, height: symbolSize.height + padTop * 2)
        let symbolOrigin = CGPoint(x: padRight, y: padTop)
        let dotRect = CGRect(
            x: symbolOrigin.x + symbolSize.width - dotDiameter * 0.55,
            y: max(0, symbolOrigin.y - dotDiameter * 0.15),
            width: dotDiameter,
            height: dotDiameter
        )
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: canvas, format: format)
        let image = renderer.image { ctx in
            baseSymbol?.draw(at: symbolOrigin)
            let haloRect = dotRect.insetBy(dx: -haloPadding, dy: -haloPadding)
            ctx.cgContext.setBlendMode(.clear)
            UIBezierPath(ovalIn: haloRect).fill()
            ctx.cgContext.setBlendMode(.normal)
            UIColor.systemBlue.resolvedColor(with: traits).setFill()
            UIBezierPath(ovalIn: dotRect).fill()
        }
        return image.withRenderingMode(.alwaysOriginal)
    }
}

struct ProgressTabLabel: View {
    let hasUnread: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if hasUnread {
            Label {
                Text("Progress")
            } icon: {
                Image(uiImage: ProgressTabIcon.unreadImage(for: colorScheme))
                    .renderingMode(.original)
            }
            .accessibilityValue(String(localized: "Unread"))
        } else {
            Label("Progress", systemImage: ProgressTabIcon.symbolName)
        }
    }
}

/// Synchronizes Progress viewing state and lightweight unread checks with tab and scene changes.
struct ProgressUnreadSync: ViewModifier {
    @ObservedObject var progress: ProgressFeedStore
    let isProgressTab: Bool
    let latestInboxID: MessageID?
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content
            .onAppear { syncViewing(active: scenePhase == .active) }
            .onChange(of: scenePhase) { _, phase in
                syncViewing(active: phase == .active)
                guard phase == .active else { return }
                Task {
                    if isProgressTab { await progress.refresh() }
                    else { await progress.checkForUnread(force: true) }
                }
            }
            .onChange(of: isProgressTab) { _, viewing in
                ProgressVideoPlayback.shared.feedVisible = viewing
                syncViewing(active: scenePhase == .active)
                if viewing { Task { await progress.refresh() } }
            }
            .onChange(of: latestInboxID) { _, _ in
                guard !isProgressTab, scenePhase == .active else { return }
                Task { await progress.checkForUnread() }
            }
    }

    private func syncViewing(active: Bool) {
        progress.setViewingFeed(isProgressTab && active)
    }
}
