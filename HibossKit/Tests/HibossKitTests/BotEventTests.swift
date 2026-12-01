// BotEvent reading: channel class (server stamp and colour fallback), key fields, addresses,
// explorer links and the built-in explorer table, and the server's record stamps.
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
        let fill = try JSONDecoder().decode(MessageMetadata.self,
                                            from: Data(#"{"options":[],"channel":{"kind":"fill"}}"#.utf8))
        XCTAssertEqual(fill.channelClass?.kind, .status, "history stamped fill on 2026-11-30 reads as status")
    }

    func testRecordStampDecodesAndRoundTrips() throws {
        let json = ##"{"options":[],"channel":{"kind":"record","severity":null,"suppressed":false,"records":[{"template":"tpl-deploys","embed":0,"columns":{"service":"api","build":"#1287","duration":"42 s"},"units":42},{"template":"tpl-failed","embed":1,"columns":{"service":"web"},"units":null}]}}"##
        let metadata = try JSONDecoder().decode(MessageMetadata.self, from: Data(json.utf8))
        let channel = try XCTUnwrap(metadata.channelClass)
        XCTAssertEqual(channel.kind, .record)
        XCTAssertEqual(channel.records, [
            BotRecordStamp(template: "tpl-deploys", embed: 0,
                           columns: ["service": "api", "build": "#1287", "duration": "42 s"], units: 42),
            BotRecordStamp(template: "tpl-failed", embed: 1, columns: ["service": "web"])])
        let again = try JSONDecoder().decode(MessageMetadata.self, from: JSONEncoder().encode(metadata))
        XCTAssertEqual(again.channelClass, channel)
    }

    func testRecordsKeepTheMessagesColumnOrderAndTheirAmounts() throws {
        let event = BotEvent(message: BotFixtures.deploy("d1", at: "2026-11-30T14:12:00Z", service: "api",
                                                         build: "#1287", seconds: 42))
        XCTAssertEqual(event.kind, .record)
        XCTAssertEqual(event.templateID, BotFixtures.deploys)
        let record = try XCTUnwrap(event.records.first)
        XCTAssertEqual(record.id, "d1#0")
        XCTAssertEqual(record.columns.map(\.name), ["service", "build", "duration"], "field order, not JSON order")
        XCTAssertEqual(record.columns.map(\.isNumber), [false, false, true])
        XCTAssertEqual(record.units, 42)
        XCTAssertEqual(record.columns(orderedBy: ["duration", "service"]).map(\.name), ["duration", "service", "build"])
        let titled = BotRecord.ordered(["total": "9 s", "service": "api", "zone": "x"],
                                       card: MessageEmbed.decode(#"{"title":"Deploy | api | 9 s","fields":[{"name":"Zone","value":"x","inline":true}]}"#))
        XCTAssertEqual(titled.map(\.name), ["service", "total", "zone"], "title parts by position, then fields")
        let empty = BotEvent(message: BotFixtures.message("e1", at: "2026-11-30T14:12:00Z", cards: [
            BotFixtures.card(title: "Deploy finished")], channel: BotChannelClass(kind: .record)))
        XCTAssertEqual(empty.kind, .status, "a record stamp without records reads as status")
        XCTAssertEqual(["#1287", "Pro", "INV-20418", "eu-west"].map { BotRecordColumn(name: "x", value: $0).isNumber },
                       [false, false, false, false])
        XCTAssertEqual(["$49.00", "-$1.50", "1,234.5 ms", "42 s", "7"].map { BotRecordColumn(name: "x", value: $0).isNumber },
                       [true, true, true, true, true])
    }

    func testKeyFieldsPutDiscriminatorsFirstAndSkipLongOrIdentifierValues() {
        let fields = [F(name: "mode", value: "live (private send)"), F(name: "Network", value: "**BSC (56)**"),
                      F(name: "signer", value: BotFixtures.wallet), F(name: "docs", value: "[guide](https://x.example)"),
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
        let event = BotEvent(message: BotFixtures.deployStarted("n1", at: "2026-11-30T10:00:00Z", service: "api"))
        XCTAssertEqual(event.keyFields.map(\.value), ["api", "blue-green", "v2.4.0"])
    }

    func testAddressesActionAddressAndExplorerLinks() throws {
        let event = BotEvent(message: BotFixtures.payoutLow("g1", at: "2026-11-30T10:00:00Z", network: "Arbitrum (42161)"))
        XCTAssertEqual(event.addresses.map(\.value), [BotFixtures.wallet])
        let address = try XCTUnwrap(event.actionAddress)
        XCTAssertEqual(address.short, "0x5EED…FEE1")
        XCTAssertEqual(address.accessibilityLabel, "Address ending FEE1")
        XCTAssertEqual(event.explorerURL(for: address)?.absoluteString, "https://arbiscan.io/address/\(BotFixtures.wallet)")

        let link = "https://explorer.example/addr/\(BotFixtures.vault)"
        let linked = BotEvent(message: BotFixtures.message("l1", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Low", color: BotFixtures.amber,
                             description: "Hash \(BotFixtures.tx("0aa1")), send to [\(BotFixtures.vault)](\(link))",
                             fields: [F(name: "network", value: "BSC (56)")])]))
        let vault = try XCTUnwrap(linked.addresses.last)
        XCTAssertEqual(linked.actionAddress, vault, "an address wins over an earlier transaction hash")
        XCTAssertEqual(linked.explorerURL(for: vault)?.absoluteString, link, "the bot's own link wins")

        let unknown = BotEvent(message: BotFixtures.message("u1", at: "2026-11-30T10:00:00Z", cards: [
            BotFixtures.card(title: "Low", description: BotFixtures.wallet, fields: [F(name: "network", value: "Solana")])]))
        XCTAssertNil(unknown.explorerURL(for: try XCTUnwrap(unknown.addresses.first)), "no guess without a known network")
    }

    func testDetectionSeparatesAddressesFromHashesAndLongerHex() {
        let hash = BotFixtures.tx("0aa1")
        let text = "tx \(hash), to \(BotFixtures.wallet), junk 0x\(String(repeating: "a", count: 50)), x0x\(String(repeating: "b", count: 40))"
        XCTAssertEqual(BotAddress.find(in: text), [BotAddress(value: hash, kind: .transaction),
                                                   BotAddress(value: BotFixtures.wallet, kind: .address)])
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

    func testNewCopyResolvesFromTheCatalogWithPlurals() throws {
        let url = try XCTUnwrap(kitResourceBundle.url(forResource: "en", withExtension: "lproj"))
        let english = try XCTUnwrap(Bundle(url: url))
        func counted(_ key: String, _ count: Int) -> String {
            String(format: english.localizedString(forKey: key, value: nil, table: nil), locale: Locale(identifier: "en"), count)
        }
        XCTAssertEqual(counted("%lld events", 1), "1 event")
        XCTAssertEqual(counted("%lld events", 3), "3 events")
        XCTAssertEqual(counted("%lld times", 1), "1 time")
        XCTAssertEqual(counted("%lld without an amount", 2), "2 without an amount")
        let zhURL = try XCTUnwrap(kitResourceBundle.url(forResource: "zh-Hans", withExtension: "lproj"))
        let chinese = try XCTUnwrap(Bundle(url: zhURL))
        XCTAssertEqual(chinese.localizedString(forKey: "Copy address", value: nil, table: nil), "复制地址")
        XCTAssertEqual(ChannelNotifyLevel.alerts.title, kitL("Alerts only"))
    }
}
