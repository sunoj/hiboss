// Message identity and localized metadata displayed by the detail card.
// Covers wire values and fallbacks from older clients.

import HibossKit
import XCTest
@testable import HiBoss

final class MessageMetaTests: XCTestCase {
    func testBranchComparisonUsesWholePathComponentsAndHostComparisonUsesTheFullHost() {
        XCTAssertNil(MessagePresentation.additionalBranch("feature/a", in: "atlas / feature/a"))
        XCTAssertEqual(MessagePresentation.additionalBranch("feature/a", in: "atlas/xfeature/a"), "feature/a")
        XCTAssertEqual(MessagePresentation.additionalBranch("main", in: "atlas/domain"), "main")
        XCTAssertEqual(MessagePresentation.agentLine(agent: "build@mini", host: "MINI", title: "atlas"),
                       "build@mini")
        XCTAssertEqual(MessagePresentation.agentLine(agent: "build@mini", host: "mini-2", title: "atlas"),
                       "build@mini · mini-2")
        XCTAssertNil(MessagePresentation.agentLine(agent: "build@mini", host: "mini", title: "build@mini"))
    }

    func testSupplementalContentKeepsLegacyFullTextAndSuppressesAnIdenticalShortBody() {
        func details(_ body: String, _ content: String?) -> String? {
            HistoryMessage(id: "example", body: body, direction: "agent_to_boss", status: "delivered",
                           priority: "normal", metadata: MessageMetadata(options: [], content: content),
                           createdAt: "").supplementalContent
        }
        let long = String(repeating: "Long message ", count: 16).trimmingCharacters(in: .whitespaces)
        XCTAssertNil(details("Short", nil))
        XCTAssertNil(details("Short", " Short "))
        XCTAssertEqual(details("Short", "## Evidence"), "## Evidence")
        XCTAssertEqual(details(long, nil), long)
        XCTAssertEqual(details(long, long), long)
        XCTAssertEqual(details(long, "Further details"), long + "\n\nFurther details")
    }

    func testKnownPlatformChannelNamesPreserveBrandCasing() {
        let names = ["ios": "iOS", "ipados": "iPadOS", "macos": "macOS", "watchos": "watchOS",
                     "cli": "CLI", "web": "Web", "api": "API", "telegram": "Telegram",
                     "discord": "Discord", "custom_source": "Custom_Source"]
        for (raw, expected) in names {
            XCTAssertEqual(AnswerSource.label(raw), expected)
        }
    }

    func testSourceAndChannelUseTheSameCaseInsensitivePlatformNames() {
        for (raw, expected) in [("IOS", "iOS"), ("macOS", "macOS"), ("ipados", "iPadOS"),
                                ("watchos", "watchOS"), ("CLI", "CLI"), ("web", "Web"), ("api", "API"),
                                ("telegram", "Telegram"), ("discord", "Discord"),
                                ("other", "Other")] {
            XCTAssertEqual(AnswerSource.label(raw), expected)
            XCTAssertEqual(DecisionSettlement(answer: "Yes", source: raw).sourceLabel, expected)
            let device = AnsweringDevice(clientID: "test", kind: raw, label: " ")
            XCTAssertEqual(DecisionSettlement(answer: "Yes", source: nil, answeredBy: device).sourceLabel,
                           expected)
        }
    }

    func testMessageTypeFallsBackForMissingAndUnknownWireValues() {
        XCTAssertEqual(MessageMeta.typeGlyph(nil).icon, "text.bubble")
        XCTAssertEqual(MessageMeta.typeGlyph("FUTURE_KIND").label, "Future Kind")
        XCTAssertEqual(MessageMeta.typeGlyph("TASK_UPDATE").label, String(localized: "Update"))
    }

    func testDetailAttributesAcceptMixedCaseAndPreserveNewWireValues() {
        XCTAssertEqual(MessageMeta.localizedPriorityName("CRITICAL"), String(localized: "Critical"))
        XCTAssertEqual(MessageMeta.localizedModeName("BLOCKING"), String(localized: "Blocking"))
        XCTAssertEqual(MessageMeta.localizedStatusName("REPLIED"), String(localized: "Replied"))
        XCTAssertEqual(MessageMeta.localizedStatusName("archived"), "Archived")
    }
}
