// The plain sentences and the live preview built from a draft: the five sentences for a template
// with a number, the wording without a number, identity or split, the noun from the name, and the
// preview's header and grouped row from the latest matching examples. Dependencies: XCTest, HibossKit.

import XCTest
@testable import HibossKit

final class TemplateSentencesTests: XCTestCase {
    func testDeploysReadsAsFiveSentences() throws {
        let draft = TemplateDraft(spec: try ChannelTemplateFixtures.deploysSpec, examples: ChannelTemplateFixtures.deploys)
        let thin = "\u{2009}"
        XCTAssertEqual(draft.sentences.map(\.text), [
            "Every message titled “Deploy finished …” with the fields service, build, duration, and region is one deploy.",
            "Add up duration, shown in s with no decimals: 42\(thin)s.",
            "The same service and build twice counts once.",
            "Split the totals by service.",
            "Each row shows service · build · duration.",
        ])
        XCTAssertEqual(draft.sentences[1].emphasis, ["duration", "42\(thin)s"])
        let bold = draft.sentences[0].attributed.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }
        XCTAssertEqual(bold.count, 1)
    }

    func testInvoicesWithDecimalsAndAnExactTitle() {
        var draft = TemplateDraft(shape: ChannelTemplateFixtures.invoiceShape)
        draft.name = "Invoices"
        draft.setTotal("amount")
        draft.toggleIdentity("invoice")
        XCTAssertEqual(draft.noun, "invoice")
        XCTAssertEqual(draft.sentences[0].text,
                       "Every message titled “Invoice paid” with the fields amount, customer, invoice, and plan is one invoice.")
        XCTAssertEqual(draft.sentences[1].text, "Add up amount, shown in $ with 2 decimals: $49.00.")
        XCTAssertEqual(draft.sentences[2].text, "The same invoice twice counts once.")
    }

    func testCountsOnlyWithoutIdentityOrSplit() {
        var draft = TemplateDraft(shape: ChannelTemplateFixtures.invoiceShape)
        draft.name = "Billing"
        XCTAssertEqual(draft.noun, "event", "a name that is not a plural falls back to event")
        XCTAssertEqual(Array(draft.sentences.map(\.text)[1...3]),
                       ["Count them; there is no number to add up.", "Every message counts, even a repeat.", "No split."])
        for column in draft.columns { draft.setColumn(column, shown: false) }
        XCTAssertEqual(draft.sentences[4].text, "Each row shows only the time.")
    }

    func testPreviewHasTheChartHeaderAndOneGroupedRow() throws {
        let draft = TemplateDraft(spec: try ChannelTemplateFixtures.deploysSpec, examples: ChannelTemplateFixtures.deploys)
        let preview = draft.preview()
        let thin = "\u{2009}"
        XCTAssertEqual(preview.hero, "131\(thin)s")
        XCTAssertEqual(preview.caption, "Total duration")
        XCTAssertEqual(preview.count, "3 deploys")
        XCTAssertEqual(preview.title, "3 × Deploys")
        XCTAssertEqual(preview.total, "131\(thin)s")
        XCTAssertEqual(preview.rows.map { $0.columns.map(\.value) },
                       [["api", "#1287", "42 s"], ["web", "#1286", "38 s"], ["worker", "#1285", "51 s"]])
        XCTAssertEqual(preview.rows.first?.tag, "api")
        XCTAssertEqual(preview.rows.first?.columns.map(\.name), ["service", "build", "duration"])
    }

    func testTheSampleComesFromTheNewestMatchingMessage() throws {
        let other = TemplateExample(title: "Deploy started", fields: [.init(name: "duration", value: "9 s")])
        let draft = TemplateDraft(spec: try ChannelTemplateFixtures.deploysSpec,
                                  examples: [other] + ChannelTemplateFixtures.deploys)
        XCTAssertEqual(draft.formattedSample, "42\u{2009}s")
        XCTAssertEqual(draft.partCount, 3, "title parts come from the newest matching title, not \"Deploy started\"")
    }

    func testCountOnlyPreviewAndNonMatchingExamples() throws {
        var spec = try ChannelTemplateFixtures.deploysSpec
        spec.value = nil
        spec.name = "Failed deploys"
        let examples = ChannelTemplateFixtures.deploys + [TemplateExample(title: "Deploy started", fields: [])]
        let preview = TemplateDraft(spec: spec, examples: Array(examples.reversed())).preview()
        XCTAssertEqual(preview.hero, "3")
        XCTAssertEqual(preview.caption, "3 failed deploys")
        XCTAssertEqual(preview.count, "counts only")
        XCTAssertNil(preview.total)
        XCTAssertEqual(preview.rows.count, 3, "the Deploy started message does not match")
    }
}
