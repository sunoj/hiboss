// Verifies which panel states a Today watching tile names instead of showing a live value.
// Exports TodayWatchingTileTests; logic only, no windows.
// Dependencies: XCTest, HibossKit PanelTaskState and HibossIsland TodayWatchingTile.

import HibossKit
import XCTest
@testable import HibossIsland

final class TodayWatchingTileTests: XCTestCase {
    func testLostFailedAndPausedPanelsNameTheirStateInsteadOfALiveValue() {
        for state in [PanelTaskState.lost, .failed, .paused] {
            XCTAssertTrue(TodayWatchingTile.showsState(state), "\(state)")
        }
        for state in [PanelTaskState.running, .completed, .cancelled] {
            XCTAssertFalse(TodayWatchingTile.showsState(state), "\(state)")
        }
    }
}
