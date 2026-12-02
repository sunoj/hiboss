// The tracked-event form model: it builds a valid spec, offers only labels the shape contains,
// drops a label from every role when it goes away, keeps column order, names title parts (the
// field wins), guesses unit and decimals from the example, and reports the server's limits.
// Dependencies: XCTest, HibossKit fixtures.

import XCTest
@testable import HibossKit

final class TemplateDraftTests: XCTestCase {
    private func deploys() throws -> TemplateDraft {
        TemplateDraft(spec: try ChannelTemplateFixtures.deploysSpec, examples: ChannelTemplateFixtures.deploys)
    }

    func testAnUneditedDraftBuildsTheSameSpec() throws {
        let draft = try deploys()
        XCTAssertEqual(draft.spec, try ChannelTemplateFixtures.deploysSpec)
        XCTAssertTrue(draft.isValid, "\(draft.issues)")
    }

    func testOnlyLabelsTheShapeContainsAreOffered() throws {
        var draft = TemplateDraft(shape: ChannelTemplateFixtures.invoiceShape)
        XCTAssertEqual(draft.labels, ["amount", "customer", "invoice", "plan"])
        XCTAssertEqual(draft.name, "")
        XCTAssertNil(draft.total)
        XCTAssertEqual(draft.identity, [])
        XCTAssertNil(draft.splitBy)
        draft.setTotal("price")
        draft.setSplit("region")
        draft.toggleIdentity("order")
        draft.setColumn("tx", shown: true)
        XCTAssertNil(draft.total)
        XCTAssertNil(draft.splitBy)
        XCTAssertEqual(draft.identity, [])
        XCTAssertFalse(draft.columns.contains("tx"))
        XCTAssertEqual(draft.issues, [.nameMissing])
    }

    func testChoosingANumberGuessesUnitAndDecimalsFromTheExample() {
        var draft = TemplateDraft(shape: ChannelTemplateFixtures.invoiceShape)
        draft.name = "Invoices"
        draft.setTotal("Amount")
        XCTAssertEqual(draft.total, "amount")
        XCTAssertEqual(draft.unit, "$")
        XCTAssertEqual(draft.decimals, 2)
        draft.toggleIdentity("invoice")
        draft.setSplit("plan")
        XCTAssertEqual(draft.spec.value, .init(field: "amount", unit: "$", decimals: 2))
        XCTAssertEqual(draft.spec.identity, ["invoice"])
        XCTAssertEqual(draft.spec.series, "plan")
        XCTAssertTrue(draft.isValid)
        draft.decimals = 9
        XCTAssertEqual(draft.decimals, 4, "the stepper stops at 4")
    }

    func testIdentityKeepsShapeOrderAndColumnsKeepTheBossOrder() throws {
        var draft = try deploys()
        draft.toggleIdentity("service")
        draft.toggleIdentity("region")
        draft.toggleIdentity("service")
        XCTAssertEqual(draft.identity, ["service", "build", "region"])
        draft.setColumn("region", shown: true)
        XCTAssertEqual(draft.columns, ["service", "build", "duration", "region"])
        draft.moveColumns(fromOffsets: IndexSet(integer: 3), toOffset: 0)
        XCTAssertEqual(draft.columns, ["region", "service", "build", "duration"])
        draft.moveColumn("duration", by: -1)
        XCTAssertEqual(draft.columns, ["region", "service", "duration", "build"])
        draft.setColumn("service", shown: false)
        XCTAssertEqual(draft.columns, ["region", "duration", "build"])
    }

    func testTitlePartsSplitNameAndPrune() throws {
        var draft = TemplateDraft(spec: TemplateSpec(name: "Deploys", match: .init(titlePrefix: "Deploy finished",
                                                     fields: ["service"]), columns: ["service"]),
                                  examples: ChannelTemplateFixtures.deploys)
        XCTAssertEqual(TemplateTitle.candidates(in: draft.examples.map(\.title)), [" | "])
        draft.toggleSeparator(" | ")
        XCTAssertEqual(draft.partCount, 3)
        draft.setPartName(2, to: "Seconds")
        draft.setPartName(1, to: "service")
        XCTAssertEqual(draft.separatorChoices, [" | "])
        XCTAssertNil(draft.partName(at: 0))
        XCTAssertEqual(draft.partName(at: 1), "service")
        XCTAssertTrue(draft.availablePartNames(at: 1).contains("service"))
        XCTAssertFalse(draft.availablePartNames(at: 2).contains("service"))
        XCTAssertEqual(draft.labels, ["service", "seconds"])
        XCTAssertEqual(draft.partsShadowedByFields, ["service"])
        draft.setTotal("seconds")
        draft.setColumn("seconds", shown: true)
        XCTAssertEqual(draft.value(of: "seconds", in: draft.examples[1]), "38 s")
        XCTAssertEqual(draft.spec.title, .init(separators: [" | "], names: ["_", "service", "seconds"]))
        draft.setPartName(2, to: nil)
        XCTAssertNil(draft.total, "an ignored part leaves every role")
        XCTAssertEqual(draft.columns, ["service"])
        XCTAssertEqual(draft.spec.title, .init(separators: [" | "], names: ["_", "service"]))
        draft.toggleSeparator(" | ")
        XCTAssertNil(draft.spec.title)
    }

    func testAtMostThreeSeparators() throws {
        var draft = try deploys()
        for separator in ["|", ":", "/", ","] { draft.toggleSeparator(separator) }
        XCTAssertEqual(draft.separators.count, 3)
        XCTAssertEqual(TemplateTitle.parts(of: "a: b | c/d", separators: ["|", ":", "/"]), ["a", "b", "c", "d"])
        XCTAssertEqual(TemplateTitle.display(" | "), "|")
    }

    func testLimitsAreReported() throws {
        var draft = try deploys()
        draft.name = String(repeating: "x", count: 41)
        draft.unit = "seconds!!"
        for column in draft.columns { draft.setColumn(column, shown: false) }
        XCTAssertEqual(Set(draft.issues), [.nameTooLong, .unitTooLong, .noColumns])
        XCTAssertFalse(draft.isValid)
        XCTAssertFalse(TemplateDraftIssue.noColumns.message.isEmpty)
    }

    func testNumbersParseLikeTheServer() {
        XCTAssertEqual(TemplateNumber.units(of: "$49.00", decimals: 2), 4_900)
        XCTAssertEqual(TemplateNumber.units(of: "42 s", decimals: 0), 42)
        XCTAssertEqual(TemplateNumber.units(of: "-1,250.55 ms", decimals: 1), -12_506)
        XCTAssertEqual(TemplateNumber.units(of: "−$3", decimals: 2), -300)
        XCTAssertNil(TemplateNumber.units(of: "eu-west", decimals: 0))
        XCTAssertEqual(TemplateNumber.format(of: "€12.5"), .init(unit: "€", decimals: 1))
        XCTAssertEqual(RecordFormat.value(units: 1250, unit: "€", decimals: 2, locale: Locale(identifier: "en_US")),
                       "€12.50")
    }
}
