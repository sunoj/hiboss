// Calculates top-edge Island frames from injected display measurements.
// Exports: IslandGeometry for notch-aware collapsed and capped expanded frames.
// Dependencies: AppKit geometry and HibossKit app constants.

import AppKit
import HibossKit

struct IslandGeometry: Equatable {
    let displayID: UInt32?
    let screenFrame: CGRect
    let visibleFrame: CGRect
    let expandedTopInset: CGFloat
    let notchFrame: CGRect?

    private static let notchSideMargin: CGFloat = 18

    init(
        screenFrame: CGRect,
        visibleFrame: CGRect? = nil,
        safeAreaTop: CGFloat = 0,
        auxiliaryTopLeftArea: CGRect? = nil,
        auxiliaryTopRightArea: CGRect? = nil,
        displayID: UInt32? = nil
    ) {
        self.displayID = displayID
        self.screenFrame = screenFrame
        self.visibleFrame = visibleFrame ?? screenFrame
        expandedTopInset = max(0, safeAreaTop)
        if safeAreaTop > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea,
            !left.isEmpty, !right.isEmpty, screenFrame.width - left.width - right.width > 0 {
            let width = screenFrame.width - left.width - right.width
            notchFrame = CGRect(
                x: screenFrame.midX - width / 2, y: screenFrame.maxY - safeAreaTop,
                width: width, height: safeAreaTop
            )
        } else {
            notchFrame = nil
        }
    }

    var collapsedFrame: CGRect {
        topFrame(
            width: max(
                AppConstants.Island.collapsedWidth, (notchFrame?.width ?? 0) + 2 * Self.notchSideMargin
            ),
            height: AppConstants.Island.collapsedHeight + expandedTopInset
        )
    }

    /// The drop target is revealed only from the middle of the notch (or of the bar on a display
    /// without one), so passing the pointer along the menu bar does not open it.
    var hotZone: CGRect {
        let base = notchFrame ?? collapsedFrame
        let width = min(Self.dropZoneWidth, base.width)
        return CGRect(x: base.midX - width / 2, y: base.minY, width: width, height: base.height)
    }

    static let dropZoneWidth: CGFloat = 80

    /// Once shown, the whole drop target (which covers the notch) keeps it revealed.
    func revealZone(dropTargetShown: Bool) -> CGRect {
        dropTargetShown ? collapsedFrame : hotZone
    }

    /// AppKit reports a pointer pinned against the top edge at `maxY`, so that row counts as inside.
    func revealZoneContains(_ point: CGPoint, dropTargetShown: Bool) -> Bool {
        Self.topEdgeInclusive(revealZone(dropTargetShown: dropTargetShown), contains: point)
    }

    /// Prefers the screen that strictly contains the point, then one whose top edge it is pinned to.
    static func screen(containing point: CGPoint, in screens: [IslandGeometry]) -> IslandGeometry? {
        screens.first { $0.screenFrame.contains(point) }
            ?? screens.first { topEdgeInclusive($0.screenFrame, contains: point) }
    }

    private static func topEdgeInclusive(_ rect: CGRect, contains point: CGPoint) -> Bool {
        rect.contains(point) || (point.y == rect.maxY && point.x >= rect.minX && point.x < rect.maxX)
    }

    func expandedFrame(contentHeight: CGFloat) -> CGRect {
        topFrame(
            width: max(AppConstants.Island.width, collapsedFrame.width),
            height: min(contentHeight + expandedTopInset, visibleFrame.height * 0.8)
        )
    }

    private func topFrame(width: CGFloat, height: CGFloat) -> CGRect {
        CGRect(
            x: (notchFrame?.midX ?? screenFrame.midX) - width / 2,
            y: screenFrame.maxY - height, width: width, height: height
        )
    }
}
