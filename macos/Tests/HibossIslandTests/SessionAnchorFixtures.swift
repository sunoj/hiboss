// Long sessions shaped like real ones, and the share of drawn pixels, for session thread window tests.
// Exports: SessionAnchorFixtures. Dependencies: AppKit, XCTest, HibossKit.

import AppKit
import HibossKit
import XCTest
@testable import HibossIsland

@MainActor
enum SessionAnchorFixtures {
    /// A long agent session shaped like a real one: short titles over long Markdown reports, asks
    /// with options and the boss's replies. Oldest first; the lazy stack must estimate unseen rows.
    static func history(count: Int, now: Date, session: String = "anchor-demo") -> [HistoryMessage] {
        (0..<count).flatMap { index -> [HistoryMessage] in
            let created = now.addingTimeInterval(Double(index - count) * 120)
            let asks = index % 3 == 0
            let report = message("\(session)-\(index)", session, "第 \(index) 次进展：服务端、CLI 与发布状态", created,
                metadata: metadata(content: markdown(index), options: asks ? ["批准全部三项", "暂不上线"] : []))
            guard asks, index < count - 1 else { return [report] }
            let reply = message("\(session)-\(index)-reply", session, "批准全部三项", created.addingTimeInterval(40),
                boss: true, replyTo: "\(session)-\(index)")
            return [report, reply]
        }
    }

    private static func message(_ id: String, _ session: String, _ body: String, _ created: Date, boss: Bool = false,
                         replyTo: String? = nil, metadata: MessageMetadata? = nil) -> HistoryMessage {
        HistoryMessage(id: MessageID(rawValue: id), body: body, agentName: "Build Agent",
            direction: boss ? "boss_to_agent" : "agent_to_boss", status: replyTo == nil ? "delivered" : "replied",
            priority: "normal", replyTo: replyTo, metadata: metadata, expiresAt: nil,
            createdAt: AttentionTestSupport.iso(created), sessionId: session, sessionLabel: "hiboss/main")
    }

    private static func metadata(content: String, options: [String]) -> MessageMetadata? {
        let json: [String: Any] = ["content": content, "options": options]
        guard let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
        return try? JSONDecoder().decode(MessageMetadata.self, from: data)
    }

    private static func markdown(_ index: Int) -> String {
        var parts = ["v3 校验器已完成并通过测试，按服务端、CLI、发布端的顺序上线。",
                     "**验证**\n- 服务端全量 1686 个测试通过\n- CLI 全量 636 个测试通过\n- panel-runtime 84 个通过"]
        for step in 0..<(1 + index % 4) {
            parts.append("**\(step + 1). 部署步骤**\n1. 目标：接受新版本的卡片。\n2. 改动：从本地 main 执行部署，"
                + "没有待执行的数据库迁移。\n3. 风险：所有发布都经过这个校验器。\n4. 回滚：退回上一个版本。")
        }
        if index % 2 == 0 { parts.append("```copy 推送命令\nbash ~/release/push.sh\n```") }
        if index % 5 == 0 { parts.append("| 项目 | 结果 |\n|---|---|\n| 服务端 | 通过 |\n| CLI | 通过 |\n| 发布端 | 待定 |") }
        return parts.joined(separator: "\n\n")
    }

    /// Share of pixels that differ clearly from the white ground: text, dividers, cards.
    /// `rect` limits the count to one area of `host`, in its coordinates.
    static func inkShare(_ host: NSView, in rect: NSRect? = nil, name: String) throws -> Double {
        host.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: rect ?? host.bounds))
        host.cacheDisplay(in: rect ?? host.bounds, to: bitmap)
        if let directory = ProcessInfo.processInfo.environment["HIBOSS_SNAPSHOT_DIR"] {
            try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
                .write(to: URL(fileURLWithPath: directory).appendingPathComponent("\(name)-anchor.png"))
        }
        var ink = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let color = bitmap.colorAt(x: x, y: y) else { continue }
                if color.brightnessComponent < 0.85 { ink += 1 }
            }
        }
        return Double(ink) / Double((bitmap.pixelsHigh / 2) * (bitmap.pixelsWide / 2))
    }
}
