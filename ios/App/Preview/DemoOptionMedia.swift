// Demo option images, bundled so screenshots and UI tests never need the network.
// Exports: DemoOptionMedia (HIBOSS_DEMO_OPTION_MEDIA=1) and DemoOptionMediaFixtures
// (pending, resolved or automatic). Dependencies: Foundation, bundled PNGs, HibossKit.

import Foundation
import HibossKit

enum DemoOptionMedia {
    static let coarse = demoCopy("Coarse grid", zh: "粗网格")
    static let fine = demoCopy("Fine grid", zh: "细网格")
    static var gridOptions: [String] {
        let grids = [coarse, fine]
        if ProcessInfo.processInfo.environment["HIBOSS_DEMO_SESSION"] == "1" {
            return grids + [String(localized: "Keep the existing grid")]
        }
        return grids
    }

    static let descriptions = [
        OptionDescription(label: coarse, text: demoCopy(
            "Larger blocks emphasize each announcement.", zh: "更大的色块能突出每条公告。")),
        OptionDescription(label: fine, text: demoCopy(
            "Smaller tiles fit more announcements at once.", zh: "更小的格子能同时放下更多公告。"))
    ]

    static var images: [OptionMedia] {
        images(enabled: ProcessInfo.processInfo.environment["HIBOSS_DEMO_OPTION_MEDIA"] == "1")
    }

    static func images(enabled: Bool) -> [OptionMedia] {
        guard enabled else { return [] }
        return [
            image(label: coarse, resource: "demo-coarse-grid"),
            image(label: fine, resource: "demo-fine-grid"),
        ].compactMap { $0 }
    }

    static func image(label: String, resource: String, caption: String? = nil) -> OptionMedia? {
        guard let url = Bundle.main.url(forResource: resource, withExtension: "png") else { return nil }
        return OptionMedia(label: label, url: url.absoluteString, caption: caption)
    }
}

enum DemoOptionMediaFixtures {
    static func queue(fallback: [HistoryMessage]) -> [HistoryMessage] {
        let state = ProcessInfo.processInfo.environment["HIBOSS_DEMO_OPTION_MEDIA"] ?? ""
        guard ["pending", "resolved", "automatic", "five-images"].contains(state) else { return fallback }
        let pending = state == "pending" || state == "five-images"
        let automatic = state == "automatic"
        let image = Bundle.main.url(forResource: "demo-coarse-grid", withExtension: "png")!
        let content = ProcessInfo.processInfo.environment["HIBOSS_DEMO_MARKDOWN_IMAGES"] == "1"
            ? "![Decision image](\(image.absoluteString))" : nil
        let extra = state == "five-images" ? ["Forest view", "Lake view", "City view"] : []
        let extraImages = extra.compactMap { DemoOptionMedia.image(label: $0, resource: "demo-fine-grid") }
        let message = HistoryMessage(
            id: "media-decision", body: "Which landscape should lead the release?",
            agentName: "worker-design", direction: "agent_to_boss",
            status: pending ? "delivered" : "replied", priority: "high", channel: "api",
            mode: "blocking", type: "approval_request",
            metadata: MessageMetadata(
                options: [" Coastal view ", "Mountain view"] + extra, optionMedia: [
                    DemoOptionMedia.image(label: "Mountain view", resource: "demo-fine-grid",
                                              caption: "Fine detail in the mountain landscape."),
                    DemoOptionMedia.image(label: "Coastal view", resource: "demo-coarse-grid",
                                              caption: "A wide view of the coastline."),
                ].compactMap { $0 } + extraImages, optionDescriptions: [
                    OptionDescription(label: "Coastal view", text: "A calm opening beside the sea."),
                    OptionDescription(label: "Mountain view", text: "A dramatic opening above the clouds.")
                ], isExpired: automatic, defaultOption: "Mountain view", content: content
            ),
            createdAt: Date().addingTimeInterval(-120).ISO8601Format(),
            sessionId: "sess-deploy", sessionLabel: "prod-release", sessionStatus: "working"
        )
        guard !pending else { return [message] }
        let device = ProcessInfo.processInfo.environment["HIBOSS_DEMO_DEVICE_LABEL"].map {
            AnsweringDevice(clientID: "demo-phone", kind: "ios", label: $0)
        }
        let reply = HistoryMessage(
            id: "media-reply", body: automatic ? "Mountain view" : "Coastal view",
            agentName: "worker-design", direction: "boss_to_agent", status: "sent",
            priority: "normal", channel: "api", mode: "async", replyTo: message.id.rawValue,
            metadata: MessageMetadata(options: [], source: device == nil ? "ios" : "api",
                                      answeredBy: device, isAutoDefault: automatic),
            createdAt: Date().addingTimeInterval(-60).ISO8601Format(),
            targetSessionId: "sess-deploy", sessionLabel: "prod-release", sessionStatus: "working"
        )
        return [message, reply]
    }
}
