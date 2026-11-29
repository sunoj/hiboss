import XCTest
@testable import HibossKit

final class PanelGlanceTests: XCTestCase {
    /// Every status word seen on real panels, with how it must read.
    func testObservedStatusWordsMatchWhole() {
        let expected: [String: PanelRowStatus] = [
            "passed": .done, "done": .done, "完成": .done, "通过": .done, "deployed": .done,
            "running": .active, "进行中": .active, "修复中": .active,
            "failed": .failed,
            "waiting on you": .needsYou, "done, to review": .needsYou,
            "pending": .other, "未开始": .other, "blocked": .needsYou, "阻塞": .needsYou, "failing": .failed, "待开工": .other, "等待": .other, "waiting": .other,
            "held": .other, "等第 1 批合并": .other, "部分等你决定": .other, "前面几批完成后再做": .other,
            "第四轮后重跑": .other, "简化必填检查中": .other, "": .other, " Passed ": .done
        ]
        for (word, status) in expected {
            XCTAssertEqual(PanelRowStatus(word: word), status, word)
        }
    }

    func testTableStatusColumnBecomesRowStrip() throws {
        let glance = try glance(elements: """
        "main":{"type":"Stack","props":{},"children":["stage","done","rows"]},
        "stage":{"type":"Status","props":{"label":"Stage","message":"Running batch 2"},"children":[]},
        "done":{"type":"Metric","props":{"label":"Done","value":{"$state":"/task/done"},"unit":"of 3"},"children":[]},
        "rows":{"type":"Table","props":{"columns":[{"id":"pkg","label":"Package"},{"id":"status","label":"Status"}],
          "rowsBinding":{"$state":"/task/rows"}},"children":[]}
        """, state: """
        {"task":{"done":1,"rows":[{"pkg":"a","status":"完成"},{"pkg":"b","status":"进行中"},{"pkg":"c","status":"未开始"}]}}
        """)
        XCTAssertEqual(glance.chart, .rows([.done, .active, .other]))
        XCTAssertEqual(glance.headline, "1 of 3")
        XCTAssertEqual(glance.headlineLabel, "Done")
        XCTAssertEqual(glance.caption, "Running batch 2")
    }

    func testTableWithoutStatusColumnIsSkippedForALaterOne() throws {
        let glance = try glance(elements: """
        "main":{"type":"Stack","props":{},"children":["notes","tasks"]},
        "notes":{"type":"Table","props":{"columns":[{"id":"decision"}],"rows":[{"decision":"x"}]},"children":[]},
        "tasks":{"type":"Table","props":{"columns":[{"id":"item"},{"id":"s","label":"Status"}],
          "rows":[{"item":"y","s":"failed"}]},"children":[]}
        """, state: "{}")
        XCTAssertEqual(glance.chart, .rows([.failed]))
    }

    func testTextOnlyPanelCaptionsItsFirstText() throws {
        let glance = try glance(elements: """
        "main":{"type":"Stack","props":{},"children":["now"]},
        "now":{"type":"Text","props":{"text":{"$state":"/task/current"}},"children":[]}
        """, state: #"{"task":{"current":"In progress: mirror fix"}}"#)
        XCTAssertNil(glance.chart)
        XCTAssertNil(glance.headline)
        XCTAssertEqual(glance.caption, "In progress: mirror fix")
    }

    func testProgressWinsOverRows() throws {
        let glance = try glance(elements: """
        "main":{"type":"Stack","props":{},"children":["bar","rows"]},
        "bar":{"type":"Progress","props":{"value":{"$state":"/task/n"},"max":4},"children":[]},
        "rows":{"type":"Table","props":{"columns":[{"id":"status"}],"rows":[{"status":"done"}]},"children":[]}
        """, state: #"{"task":{"n":1}}"#)
        XCTAssertEqual(glance.chart, .progress(0.25, label: "Progress"))
    }

    func testUnrecognisedStatusWordsFallBackToTheCaption() throws {
        let glance = try glance(elements: """
        "main":{"type":"Stack","props":{},"children":["stage","rows"]},
        "stage":{"type":"Status","props":{"label":"Stage","message":"Soak test"},"children":[]},
        "rows":{"type":"Table","props":{"columns":[{"id":"status"}],
          "rows":[{"status":"healthy"},{"status":"green"}]},"children":[]}
        """, state: "{}")
        XCTAssertNil(glance.chart)
        XCTAssertEqual(glance.caption, "Soak test")
    }

    func testCountsKeepDisplayOrderAndSkipEmpty() {
        let counts = PanelRowStatus.counts([.other, .done, .failed, .done])
        XCTAssertEqual(counts.map(\.0), [.done, .failed, .other])
        XCTAssertEqual(counts.map(\.1), [2, 1, 1])
    }

    private func glance(elements: String, state: String) throws -> PanelGlance {
        let json = """
        {"protocolVersion":2,"catalogId":"hiboss.panel","catalogVersion":1,
         "spec":{"root":"main","elements":{\(elements)}},"stateSchema":{},"initialState":\(state)}
        """
        let fixture = try PanelFixture(name: "glance", data: Data(json.utf8))
        return PanelGlance(fixture: fixture, state: fixture.initialState)
    }
}
