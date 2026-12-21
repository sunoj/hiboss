// Catalog v4: the Steps, Timeline and Compare rules from docs/live-panels/catalog-v4.md, and the
// agent-task reference card drawn off screen in light and dark at phone and pane widths.
// Exports: PanelV4Tests. Writes PNGs when HIBOSS_PANEL_SHOTS names a folder.
// Dependencies: SwiftUI ImageRenderer, ImageIO, XCTest and the panel-runtime agent-task fixture.

import ImageIO
import SwiftUI
import XCTest
@testable import HibossKit

@MainActor
final class PanelV4Tests: XCTestCase {
    private static let fixtureURL = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("../../../panel-runtime/fixtures/examples/agent-task.json").standardizedFileURL

    private func props(_ json: String) throws -> [String: PanelValue] {
        try XCTUnwrap(JSONDecoder().decode(PanelValue.self, from: Data(json.utf8)).object)
    }

    func testStepsCountDoneStepsShowActivityOnlyWhileActiveAndListAgentsOnce() throws {
        let model = PanelStepsModel(props: try props(#"""
        {"label":"Ship","startedAt":"2026-12-21T07:00:00Z","items":[
          {"title":"A","status":"Done","agent":"gemini","activity":"stale"},
          {"title":"B","status":"In progress","agent":"claude","activity":"Writing","retries":2},
          {"title":"C","status":"Blocked","agent":"gemini","note":"needs a key"},
          {"title":"D","status":"Waiting","agent":"codex","retries":-1}]}
        """#))
        XCTAssertEqual(model.steps.map(\.status), [.done, .active, .blocked, .pending], "an unknown status reads as Pending")
        XCTAssertEqual(model.doneCount, 1)
        XCTAssertEqual(model.steps.map(\.activity), [nil, "Writing", nil, nil])
        XCTAssertEqual(model.steps.map(\.retries), [0, 2, 0, 0])
        XCTAssertEqual(model.agents, ["gemini", "claude", "codex"])
        let start = try XCTUnwrap(model.startedAt)
        XCTAssertEqual(model.runtime(now: start.addingTimeInterval(95)), 95, "runs to now without endedAt")
    }

    func testStepsRuntimeStopsAtEndAndIsAbsentWithoutStart() throws {
        let ended = PanelStepsModel(props: try props(#"{"label":"x","items":[],"startedAt":"2026-12-21T07:00:00Z","endedAt":"2026-12-21T07:09:30Z"}"#))
        XCTAssertEqual(ended.runtime(now: .distantFuture), 570)
        XCTAssertNil(PanelStepsModel(props: try props(#"{"label":"x","items":[]}"#)).runtime(now: .now))
    }

    func testTimelineIsNewestFirstWithUndatedEventsLastAndAHiddenCount() throws {
        let model = PanelTimelineModel(props: try props(#"""
        {"label":"Deploy","limit":3,"events":[
          {"at":"2026-12-21T07:00:00Z","label":"start"},{"at":"soon","label":"undated"},
          {"at":"2026-12-21T07:09:00Z","label":"live","tone":"positive"},{"at":"2026-12-21T07:05:00Z","label":"smoke"}]}
        """#))
        XCTAssertEqual(model.events.map(\.label), ["live", "smoke", "start"])
        XCTAssertEqual(model.hidden, 1)
        XCTAssertEqual(model.events.first?.tone, .positive)
    }

    func testCompareMarksTheBetterValueTiesAndGapsAndNamesTheRecommendation() throws {
        let model = PanelCompareModel(props: try props(#"""
        {"label":"Plans","options":[{"id":"a","label":"A"},{"id":"b","label":"B"},{"id":"c","label":"C"}],
         "rows":[{"label":"Cost","values":{"a":3,"b":1,"c":1},"better":"lower","unit":"$"},
                 {"label":"Speed","values":{"a":9,"b":null},"better":"higher"},
                 {"label":"Tone","values":{"a":"Pass","b":"Pass","c":"Fail"}}],
         "recommend":{"id":"b","reason":"cheapest"}}
        """#))
        XCTAssertEqual(model.rows[0].cells.map(\.best), [false, true, true], "a tie marks every tied cell")
        XCTAssertEqual(model.rows[0].cells[1].text, "1 $")
        XCTAssertEqual(model.rows[1].cells.map(\.text), ["9", "—", "—"])
        XCTAssertEqual(model.rows[1].cells.map(\.best), [false, false, false], "one number has nothing to beat")
        XCTAssertEqual(model.rows[2].cells.map(\.best), [false, false, false])
        XCTAssertEqual(model.recommended?.label, "B")
        XCTAssertEqual(model.recommended?.reason, "cheapest")
    }

    func testAgentMarksGiveKnownRuntimesAToneAndOthersNone() {
        XCTAssertEqual(PanelAgentMark("claude-opus").tone, .warning)
        XCTAssertEqual(PanelAgentMark("Gemini").initial, "G")
        XCTAssertNil(PanelAgentMark("qwen").tone)
    }

    func testMessageCardsDecodeTheV4Components() throws {
        let body = #"{"catalogVersion":4,"spec":{"root":"s","elements":{"s":{"type":"Steps","props":{"label":"x","items":{"$state":"/items"}},"children":[]}}},"state":{"items":[]}}"#
        XCTAssertNotNil(MessageCard(body: body))
        XCTAssertNil(MessageCard(body: body.replacingOccurrences(of: #""catalogVersion":4"#, with: #""catalogVersion":5"#)))
    }

    func testAgentTaskCardRendersEveryV4ComponentInBothAppearances() throws {
        let fixture = try PanelFixture(name: "agent-task", data: Data(contentsOf: Self.fixtureURL))
        PanelBoxImageCache.store(try Self.screenshot(), id: "bx_example_pricing")
        let store = PanelStore(fixture: fixture)
        for element in [fixture.spec.root, "log", "shot", "plans"] {
            for width in [390.0, 690.0] {
                for scheme in [ColorScheme.light, .dark] {
                    let view = PanelRenderer(spec: fixture.spec, store: store, mode: .preview, elementID: element)
                        .padding(20).frame(width: width)
                        .background(scheme == .dark ? Color(white: 0.1) : Color.white)
                        .environment(\.colorScheme, scheme)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 2
                    let image = try XCTUnwrap(renderer.cgImage, element)
                    XCTAssertGreaterThan(image.height, 160, "\(element) rendered \(image.height) px high")
                    try write(image, name: "v4-\(element)-\(Int(width))-\(scheme == .dark ? "dark" : "light")")
                }
            }
        }
    }

    func testNativeViewsDrawFromTheirModelsAlone() throws {
        let steps = PanelStepsModel(props: try props(#"{"label":"x","items":[{"title":"A","status":"Done"}]}"#))
        let events = PanelTimelineModel(props: try props(#"{"label":"y","events":[{"at":"2026-12-21T07:00:00Z","label":"A"}]}"#))
        let compare = PanelCompareModel(props: try props(#"{"label":"z","options":[{"id":"a","label":"A"},{"id":"b","label":"B"}],"rows":[{"label":"n","values":{"a":1,"b":2}}]}"#))
        let views: [AnyView] = [AnyView(PanelNativeSteps(model: steps)), AnyView(PanelNativeTimeline(model: events)),
                                AnyView(PanelNativeCompare(model: compare))]
        for view in views {
            let image = try XCTUnwrap(ImageRenderer(content: view.frame(width: 320)).cgImage)
            XCTAssertGreaterThan(image.height, 40)
        }
    }

    func testStepsFooterOnlyWhenItSaysMoreThanTheRows() throws {
        func height(_ json: String) throws -> Int {
            let model = PanelStepsModel(props: try props(json))
            return try XCTUnwrap(ImageRenderer(content: PanelNativeSteps(model: model).frame(width: 320)).cgImage).height
        }
        let rows = #"[{"title":"A","status":"Done","agent":"claude"},{"title":"B","status":"Done","agent":"%@"}]"#
        let one = try height(#"{"label":"x","items":"# + String(format: rows, "claude") + "}")
        let two = try height(#"{"label":"x","items":"# + String(format: rows, "codex") + "}")
        XCTAssertLessThan(one, two, "one agent and no runtime: each row already names the agent, so no footer")
    }

    /// A stand-in screenshot: three page widths side by side.
    private static func screenshot() throws -> CGImage {
        let context = try XCTUnwrap(CGContext(data: nil, width: 1040, height: 500, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.96, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 1040, height: 500))
        for (x, width) in [(40.0, 180.0), (260.0, 300.0), (600.0, 400.0)] {
            context.setFillColor(CGColor(red: 0.11, green: 0.37, blue: 0.85, alpha: 1))
            context.fill(CGRect(x: x, y: 60, width: width, height: 380))
        }
        return try XCTUnwrap(context.makeImage())
    }

    private func write(_ image: CGImage, name: String) throws {
        guard let directory = ProcessInfo.processInfo.environment["HIBOSS_PANEL_SHOTS"] else { return }
        let url = URL(fileURLWithPath: directory).appendingPathComponent(name + ".png")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
