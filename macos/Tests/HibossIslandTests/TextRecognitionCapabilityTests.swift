// Proves OCR assertions skip with a reason when Vision's recognizer cannot run, and fail otherwise.
// Exports: TextRecognitionCapabilityTests; logic-only, opens no windows and runs no OCR.
// Dependencies: TextRecognitionCapability and XCTest.

import XCTest

final class TextRecognitionCapabilityTests: XCTestCase {
    /// Same shape as the errors Vision threw during the 2026-11-30 release run.
    private enum RecognizerError: Error {
        case e5rtError(String, Int)
    }

    private struct InvalidTransition: Error, CustomStringConvertible {
        var description: String { "InvalidTransition { \n  phase: idle\n  targetPhase: failed(deinit)\n}" }
    }

    private struct RenderingMismatch: Error {}

    func testModelLoadFailureSkipsWithTheReasonAndLaterRequestsSkipWithoutRunning() throws {
        let capability = TextRecognitionCapability()
        let failure = RecognizerError.e5rtError(
            "e5rt_execution_stream_operation_create_precompiled_compute_operation_with_options call failed", 13)
        XCTAssertThrowsError(try capability.run { throw failure }) { error in
            XCTAssertEqual((error as? XCTSkip)?.message, "Vision text recognition is unavailable on this Mac "
                + "(\(failure)); the OCR assertion was not run")
        }
        var ranAgain = false
        XCTAssertThrowsError(try capability.run { ranAgain = true }) { XCTAssertTrue($0 is XCTSkip) }
        XCTAssertFalse(ranAgain, "A recognizer that failed to load is not waited on again")
    }

    func testBrokenRecognizerStateSkipsOnOneLine() {
        XCTAssertEqual(TextRecognitionCapability.unavailableReason(for: InvalidTransition()),
            "Vision text recognition is unavailable on this Mac "
                + "(InvalidTransition { phase: idle targetPhase: failed(deinit) }); the OCR assertion was not run")
    }

    func testOtherErrorsStillFailAndWorkingRecognitionRuns() throws {
        let capability = TextRecognitionCapability()
        XCTAssertThrowsError(try capability.run { throw RenderingMismatch() }) {
            XCTAssertTrue($0 is RenderingMismatch, "\($0)")
        }
        var ran = false
        try capability.run { ran = true }
        XCTAssertTrue(ran)
    }

    @MainActor
    func testPollingOnAnUnavailableRecognizerSkipsInsteadOfTimingOut() async throws {
        let started = ContinuousClock.now
        do {
            try await waitForRecognizedText { throw XCTSkip("recognizer unavailable") }
            XCTFail("The skip must reach the test")
        } catch let skip as XCTSkip {
            XCTAssertEqual(skip.message, "recognizer unavailable")
        }
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(1), "No 2 s poll before skipping")
    }
}
