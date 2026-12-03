// Exercises gesture arbitration between the Today decision deck and its surrounding scroll view.
// Tap and press interactions on cards keep precedence over the deck pan.

import UIKit
import XCTest
@testable import HiBoss

@available(iOS 18, *)
@MainActor
final class TodayDeckPanTests: XCTestCase {
    private let delegate = TodayDeckPan.Coordinator()

    func testOnlyHorizontalIntentStartsTheDeckPan() {
        let pan = TranslatedPan()
        for (translation, expected) in [(CGPoint(x: -10, y: 1), true), (CGPoint(x: 1, y: -10), false),
                                        (CGPoint(x: 10, y: 10), false), (.zero, false)] {
            pan.offset = translation
            XCTAssertEqual(delegate.gestureRecognizerShouldBegin(pan), expected)
        }
    }

    func testNonPanGesturesCannotStartDeckNavigation() {
        XCTAssertFalse(delegate.gestureRecognizerShouldBegin(UITapGestureRecognizer()))
    }

    func testDeckWaitsForCardTapAndPressRecognizers() {
        let pan = UIPanGestureRecognizer()
        for other in [UITapGestureRecognizer(), UILongPressGestureRecognizer()] as [UIGestureRecognizer] {
            XCTAssertTrue(delegate.gestureRecognizer(pan, shouldBeRequiredToFailBy: other))
        }
        XCTAssertFalse(delegate.gestureRecognizer(pan, shouldBeRequiredToFailBy: UIPanGestureRecognizer()))
    }

    func testOnlyScrollViewsRecognizeAlongsideTheDeckPan() {
        let pan = UIPanGestureRecognizer()
        let scroll = UIScrollView()
        let scrollPan = scroll.panGestureRecognizer
        XCTAssertTrue(delegate.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: scrollPan))
        let tap = UITapGestureRecognizer()
        XCTAssertFalse(delegate.gestureRecognizer(pan, shouldRecognizeSimultaneouslyWith: tap))
    }
}

private final class TranslatedPan: UIPanGestureRecognizer {
    var offset = CGPoint.zero
    override func translation(in view: UIView?) -> CGPoint { offset }
}
