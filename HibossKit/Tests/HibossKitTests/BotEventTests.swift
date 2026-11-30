// BotEvent reading: channel class (server stamp and colour fallback), key fields, addresses,
// top-up address, explorer links and the built-in explorer table, and fill cards.
// Dependencies: XCTest, HibossKit and the synthetic BotFixtures.

import XCTest
@testable import HibossKit

final class BotEventTests: XCTestCase {
    private typealias F = BotFixtures.Field

    func testColourClassesMatchTheServerRule() {
        XCTAssertEqual(BotChannelClass.severity(ofColor: 0xFF0000), .critical)
        XCTAssertEqual(BotChannelClass.severity(ofColor: 0xFF0055), .critical, "hue 340 is critical")
        XCTAssertNil(BotChannelClass.severity(ofColor: 0xFF0066), "hue 336 is neither")
        XCTAssertEqual(BotChannelClass.severity(ofColor: 0xFFA500), .warning)
        XCTAssertEqual(BotChannelClass.severity(ofColor: 0xFFEE00), .warning, "yellow, hue 56")
        XCTAssertNil(BotChannelClass.severity(ofColor: 0x2ECC71))
        XCTAssertNil(BotChannelClass.severity(ofColor: 0x808080), "grey has no saturation")
        XCTAssertNil(BotChannelClass.severity(ofColor: 0x300000), "too dark")
        XCTAssertNil(BotChannelClass.severity(ofColor: nil))
    }

    func testServerClassWinsAndTheFallbackUsesTheWorstCardThenPriority() throws {
        let stamped = BotEvent(message: BotFixtures.message("m1", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Red but quiet", color: BotFixtures.red)],
            channel: BotChannelClass(kind: .status, suppressed: true)))
        XCTAssertEqual(stamped.kind, .status)
        XCTAssertNil(stamped.severity)
        XCTAssertTrue(stamped.isSuppressed)

        let worst = BotEvent(message: BotFixtures.message("m2", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "A", color: BotFixtures.amber), BotFixtures.card(title: "B", color: BotFixtures.red)]))
        XCTAssertEqual(worst.kind, .alert)
        XCTAssertEqual(worst.severity, .critical)

        let green = BotEvent(message: BotFixtures.message("m3", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Up", color: BotFixtures.green)]))
        XCTAssertEqual(green.kind, .status)

        let high = BotEvent(message: BotFixtures.message("m4", at: "2026-11-30T10:00:00Z", cards: [],
                                                         text: "Zone down\nOrigin unreachable", priority: "high"))
        XCTAssertEqual(high.kind, .alert)
        XCTAssertEqual(high.severity, .warning)
        XCTAssertEqual(high.title, "Zone down")
        XCTAssertEqual(high.description, "Origin unreachable")
        let plain = BotEvent(message: BotFixtures.message("m5", at: "2026-11-30T10:00:00Z", cards: [], text: "Hello"))
        XCTAssertEqual(plain.kind, .status)
    }

    func testMetadataChannelDecodesAndRoundTrips() throws {
        let json = #"{"options":[],"channel":{"kind":"alert","severity":"critical","suppressed":false}}"#
        let metadata = try JSONDecoder().decode(MessageMetadata.self, from: Data(json.utf8))
        XCTAssertEqual(metadata.channelClass, BotChannelClass(kind: .alert, severity: .critical))
        let again = try JSONDecoder().decode(MessageMetadata.self, from: JSONEncoder().encode(metadata))
        XCTAssertEqual(again.channelClass, metadata.channelClass)
        let unknown = try JSONDecoder().decode(MessageMetadata.self,
                                               from: Data(#"{"options":[],"channel":{"kind":"later"}}"#.utf8))
        XCTAssertNil(unknown.channelClass, "an unknown kind falls back to the colour rule")
    }

    func testKeyFieldsPutDiscriminatorsFirstAndSkipLongOrIdentifierValues() {
        let fields = [F(name: "mode", value: "live (private send)"), F(name: "Network", value: "**BSC (56)**"),
                      F(name: "executor", value: BotFixtures.executor), F(name: "docs", value: "[guide](https://x.example)"),
                      F(name: "note", value: "a value that is far too long for a chip"),
                      F(name: "region", value: "eu-west"), F(name: "version", value: "0.1.51"),
                      F(name: "block", value: "not inline", inline: false)]
        let event = BotEvent(message: BotFixtures.message("k1", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Started", fields: fields)]))
        XCTAssertEqual(event.keyFields, [BotKeyField(name: "Network", value: "BSC (56)", isTag: true),
                                         BotKeyField(name: "region", value: "eu-west", isTag: false),
                                         BotKeyField(name: "mode", value: "live (private send)", isTag: false)])
        let versioned = BotEvent(message: BotFixtures.message("k2", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Started", fields: [F(name: "version", value: "0.1.51")])]))
        XCTAssertEqual(versioned.keyFields, [BotKeyField(name: "version", value: "v0.1.51", isTag: false)])
    }

    /// A bare count or amount means nothing without its field name, so it stays in the expanded list.
    func testBareNumbersAreNotKeyFields() {
        let fields = [F(name: "network", value: "Arbitrum (42161)"), F(name: "mode", value: "live (private send)"),
                      F(name: "send endpoints", value: "3"), F(name: "daily loss cap", value: "$50"),
                      F(name: "version", value: "0.1.51")]
        let event = BotEvent(message: BotFixtures.message("n1", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "px-filler started", fields: fields)]))
        XCTAssertEqual(event.keyFields.map(\.value), ["Arbitrum (42161)", "live (private send)", "v0.1.51"])
    }

    func testAddressesTopUpAndExplorerLinks() throws {
        let event = BotEvent(message: BotFixtures.gasWarning("g1", at: "2026-11-30T10:00:00Z", network: "Arbitrum (42161)"))
        XCTAssertEqual(event.addresses.map(\.value), [BotFixtures.executor])
        let topUp = try XCTUnwrap(event.topUpAddress)
        XCTAssertEqual(topUp.short, "0x5EED…FEE1")
        XCTAssertEqual(topUp.accessibilityLabel, "Address ending FEE1")
        XCTAssertEqual(event.actionAddress, topUp)
        XCTAssertEqual(event.explorerURL(for: topUp)?.absoluteString, "https://arbiscan.io/address/\(BotFixtures.executor)")

        let link = "https://explorer.example/addr/\(BotFixtures.filler)"
        let linked = BotEvent(message: BotFixtures.message("l1", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Low", color: BotFixtures.amber,
                             description: "Send to [\(BotFixtures.filler)](\(link))",
                             fields: [F(name: "network", value: "BSC (56)")])]))
        let filler = try XCTUnwrap(linked.addresses.first)
        XCTAssertNil(linked.topUpAddress)
        XCTAssertEqual(linked.explorerURL(for: filler)?.absoluteString, link, "the bot's own link wins")

        let unknown = BotEvent(message: BotFixtures.message("u1", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Low", description: BotFixtures.executor, fields: [F(name: "network", value: "Solana")])]))
        XCTAssertNil(unknown.explorerURL(for: try XCTUnwrap(unknown.addresses.first)), "no guess without a known network")
    }

    func testDetectionSeparatesAddressesFromHashesAndLongerHex() {
        let hash = BotFixtures.tx("0aa1")
        let text = "tx \(hash), to \(BotFixtures.executor), junk 0x\(String(repeating: "a", count: 50)), x0x\(String(repeating: "b", count: 40))"
        XCTAssertEqual(BotAddress.find(in: text), [BotAddress(value: hash, kind: .transaction),
                                                   BotAddress(value: BotFixtures.executor, kind: .address)])
        XCTAssertEqual(BotAddress.topUp(in: "please Top-up: `\(BotFixtures.executor)` soon")?.value, BotFixtures.executor)
        XCTAssertNil(BotAddress.topUp(in: "topped \(BotFixtures.executor)"))
        XCTAssertEqual(BotAddress(value: hash, kind: .transaction).accessibilityLabel, "Transaction ending 0aa1")
    }

    func testExplorerTableMatchesByChainIDOrName() throws {
        let cases: [(String, String)] = [("Ethereum", "etherscan.io"), ("BSC (56)", "bscscan.com"),
                                         ("bnb smart chain", "bscscan.com"), ("Polygon (137)", "polygonscan.com"),
                                         ("arbitrum one", "arbiscan.io"), ("chain 42161", "arbiscan.io"),
                                         ("OP Mainnet (10)", "optimistic.etherscan.io"), ("BASE", "basescan.org"),
                                         ("mainnet (1)", "etherscan.io")]
        for (value, host) in cases {
            XCTAssertEqual(BotExplorer.match(value)?.host, host, value)
        }
        XCTAssertNil(BotExplorer.match("database"))
        XCTAssertNil(BotExplorer.match("Solana"))
        let bsc = try XCTUnwrap(BotExplorer.match("BSC (56)"))
        XCTAssertEqual(bsc.url(for: BotAddress(value: BotFixtures.tx("0aa1"), kind: .transaction))?.absoluteString,
                       "https://bscscan.com/tx/\(BotFixtures.tx("0aa1"))")
    }

    func testFillCardsDecodeNetworkPairProviderNetAndReferences() throws {
        let event = BotEvent(message: BotFixtures.message("f1", at: "2026-11-30T14:12:00Z", cards: [
            BotFixtures.fillCard(network: "BSC", pair: "USDT/ANTB", provider: "alpha", net: "$0.0619", tail: "0aa1"),
            BotFixtures.fillCard(network: "Arbitrum", pair: "USDC/WETH", provider: "beta", net: "-$0.01", tail: "0bb2"),
            BotFixtures.fillCard(network: "BSC", pair: "A/B", provider: "beta", net: "n/a", tail: "0cc3"),
        ], channel: BotChannelClass(kind: .fill)))
        XCTAssertEqual(event.fills.count, 3)
        let first = event.fills[0]
        XCTAssertEqual(first.id, "f1#0")
        XCTAssertEqual([first.network, first.pair, first.provider, first.net], ["BSC", "USDT/ANTB", "alpha", "$0.0619"])
        XCTAssertEqual(first.netUnits, 619)
        XCTAssertEqual(first.tx?.kind, .transaction)
        XCTAssertEqual(first.txURL?.host(), "bscscan.com")
        XCTAssertEqual(event.fills[1].netUnits, -100)
        XCTAssertNil(event.fills[2].netUnits)
        XCTAssertEqual(BotFill.units("$1.25"), 12_500)
        XCTAssertNil(BotFill.units("$0.00001"))
    }

    func testNewCopyResolvesFromTheCatalogWithPlurals() throws {
        let url = try XCTUnwrap(kitResourceBundle.url(forResource: "en", withExtension: "lproj"))
        let english = try XCTUnwrap(Bundle(url: url))
        func counted(_ key: String, _ count: Int) -> String {
            String(format: english.localizedString(forKey: key, value: nil, table: nil), locale: Locale(identifier: "en"), count)
        }
        XCTAssertEqual(counted("%lld orders filled", 1), "1 order filled")
        XCTAssertEqual(counted("%lld orders filled", 3), "3 orders filled")
        XCTAssertEqual(counted("%lld times", 1), "1 time")
        XCTAssertEqual(counted("%lld fills", 11), "11 fills")
        let zhURL = try XCTUnwrap(kitResourceBundle.url(forResource: "zh-Hans", withExtension: "lproj"))
        let chinese = try XCTUnwrap(Bundle(url: zhURL))
        XCTAssertEqual(chinese.localizedString(forKey: "Copy top-up address", value: nil, table: nil), "复制充值地址")
        XCTAssertEqual(ChannelNotifyLevel.alerts.title, kitL("Alerts only"))
    }
}
