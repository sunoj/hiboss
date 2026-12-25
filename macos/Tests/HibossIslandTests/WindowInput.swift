// Real key and mouse events for tests that drive a hosted window.
// Exports: NSWindow.press, click and sendShortcut.
// Dependencies: AppKit, XCTest and waitForCondition.

import AppKit
import XCTest

@MainActor
extension NSWindow {
    enum TestKey: UInt16 {
        case `return` = 36, escape = 53, downArrow = 125
        var characters: String {
            switch self {
            case .return: "\r"
            case .escape: "\u{1b}"
            case .downArrow: "\u{F701}"
            }
        }
    }

    func press(_ key: TestKey) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(with: type, location: .zero,
                modifierFlags: key == .downArrow ? [.numericPad, .function] : [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber, context: nil,
                characters: key.characters, charactersIgnoringModifiers: key.characters, isARepeat: false,
                keyCode: key.rawValue) else { return XCTFail("no key event") }
            sendEvent(event)
        }
    }

    func click(at point: NSPoint) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1) else { return XCTFail("no mouse event") }
            sendEvent(event)
        }
    }

    /// Command-Return, the composer's send shortcut.
    func sendShortcut(expectHandled: Bool = true) async throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber, context: nil,
            characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        if expectHandled { try await waitForCondition { self.performKeyEquivalent(with: event) } }
        else { _ = performKeyEquivalent(with: event) }
    }
}
