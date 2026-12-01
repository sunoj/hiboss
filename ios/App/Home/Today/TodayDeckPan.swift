// The Today deck's horizontal pan: it begins only on horizontal intent, so the vertical scroll keeps its own.
// Exports: TodayDeckPan (iOS 18 and later).
// Dependencies: SwiftUI UIGestureRecognizerRepresentable and UIKit.

import SwiftUI
import UIKit

/// Begin only on horizontal intent so the vertical Today scroll can keep its own pan.
@available(iOS 18, *)
struct TodayDeckPan: UIGestureRecognizerRepresentable {
    let changed: (CGFloat) -> Void
    let ended: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.maximumNumberOfTouches = 1
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let offset = recognizer.translation(in: recognizer.view?.window).x
        switch recognizer.state {
        case .began, .changed: changed(offset)
        case .ended: ended(offset)
        case .cancelled, .failed: ended(0)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let translation = pan.translation(in: pan.view?.window)
            return abs(translation.x) > abs(translation.y)
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool { other is UITapGestureRecognizer || other is UILongPressGestureRecognizer }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool { other.view is UIScrollView }
    }
}
