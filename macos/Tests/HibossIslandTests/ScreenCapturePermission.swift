// Screenshot tests skip, rather than fail, where this test process may not capture the screen.
// Exports: ScreenCapturePermission.require(), called right before each /usr/sbin/screencapture launch.
// Dependencies: CoreGraphics screen-capture preflight and XCTest.

import CoreGraphics
import XCTest

enum ScreenCapturePermission {
    /// A terminal that disclaims responsibility for its children (Chime, iTerm) leaves the test
    /// process without Screen Recording even when the terminal has it; `screencapture` then exits 1
    /// with "could not create image from display". That is the environment, not the app, so the
    /// assertion is reported as skipped with the reason, never as passed.
    static func require() throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw XCTSkip("Screen Recording is not granted to this test process; the screenshot assertion was not run")
        }
    }
}
