// Renders a message body with a Markdown table into PNGs for review when HIBOSS_RENDER_DIR is set
// (a hidden window; nothing on screen). Dependencies: XCTest, AppKit, SwiftUI, HibossKit.

import AppKit
import HibossKit
import SwiftUI
import XCTest

@MainActor
final class MessageTableRenderTests: XCTestCase {
    func testRenderForReview() async throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_RENDER_DIR"] else {
            throw XCTSkip("Set HIBOSS_RENDER_DIR to render the table for review")
        }
        let body = """
        The release evidence is one remote task per check, and each task runs the full precheck first.

        | Option | Release time | Cost per release | Mac | Work |
        |---|---|---|---|---|
        | **A. Batch on colab-gpu** | about 30–45 min (fresh runtime about 5 min, one build about 8 min) | about 1.3–1.8 compute units | free during release | about half a day |
        | **B. Keep the Mac** | about 35 min | 0 | busy for those 35 min | none |

        One task per journey on colab-gpu (no batch) would take about 60 min, so it's not offered.
        """
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 420),
                styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: appearance)
            window.contentViewController = NSHostingController(rootView: MessageMarkdownView(body)
                .padding(24).frame(width: 760, alignment: .topLeading).background(Color(nsColor: .windowBackgroundColor)))
            try await SettingsWindowCapture.write(window, directory: directory, name: "message-table-\(name)")
            window.close()
        }
    }
}
