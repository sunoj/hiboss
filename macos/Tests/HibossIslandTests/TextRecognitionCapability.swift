// OCR assertions skip, rather than fail, where Vision cannot run text recognition on this Mac.
// Exports: TextRecognitionCapability.perform(_:on:), the one entry point for test OCR requests,
// and waitForRecognizedText(_:) for polling on OCR.
// Dependencies: Vision, os.OSAllocatedUnfairLock, XCTest, and waitForCondition.

import os
import Vision
import XCTest

final class TextRecognitionCapability: Sendable {
    static let shared = TextRecognitionCapability()

    private let lost = OSAllocatedUnfairLock<String?>(initialState: nil)

    /// Runs `request` on `handler`. Vision loads its recognizer through the system Neural Engine
    /// compiler; when that service fails (e5rt precompiled compute operation error) or a failed
    /// load leaves the recognizer broken (`InvalidTransition ... failed(deinit)`), the machine
    /// cannot read text, so the OCR assertion is reported as skipped with the reason, and every
    /// later OCR assertion in this test process skips at once instead of waiting on the service.
    /// Any other error, and any wrong or missing text, still fails the test.
    static func perform(_ request: VNRecognizeTextRequest, on handler: VNImageRequestHandler) throws {
        try shared.run { try handler.perform([request]) }
    }

    func run(_ recognition: () throws -> Void) throws {
        if let reason = lost.withLock({ $0 }) { throw XCTSkip(reason) }
        do {
            try recognition()
        } catch {
            guard let reason = Self.unavailableReason(for: error) else { throw error }
            lost.withLock { $0 = $0 ?? reason }
            throw XCTSkip(reason)
        }
    }

    /// The skip reason when `error` says Vision's recognizer could not run here; nil otherwise.
    static func unavailableReason(for error: Error) -> String? {
        let text = String(describing: error)
        guard text.contains("e5rt") || text.contains("InvalidTransition") else { return nil }
        let summary = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
        return "Vision text recognition is unavailable on this Mac (\(summary)); "
            + "the OCR assertion was not run"
    }
}

/// `waitForCondition` for a condition read by OCR: a recognizer that cannot run on this Mac skips
/// the test at once instead of polling into a timeout. Other OCR errors count as "not yet".
@MainActor
func waitForRecognizedText(
    file: StaticString = #filePath, line: UInt = #line,
    _ condition: @escaping @MainActor () throws -> Bool
) async throws {
    var skip: XCTSkip?
    try await waitForCondition(file: file, line: line) {
        do {
            return try condition()
        } catch let unavailable as XCTSkip {
            skip = unavailable
            return true
        } catch {
            return false
        }
    }
    if let skip { throw skip }
}
