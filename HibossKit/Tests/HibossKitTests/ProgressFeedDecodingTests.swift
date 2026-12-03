// Decoder coverage for the progress-feed wire format.
// Exports: ProgressFeedDecodingTests for posts with and without media dimensions.
// Dependencies: XCTest and HibossKit Codable models.

import XCTest
@testable import HibossKit

final class ProgressFeedDecodingTests: XCTestCase {
    func testDecodesPostWithNoMedia() throws {
        let post = try decodePost(["session_id": NSNull(), "media": [], "tags": []])
        XCTAssertEqual(post.id, "p1")
        XCTAssertEqual(post.project, "hiboss")
        XCTAssertEqual(post.agentId, "ak1")
        XCTAssertEqual(post.agentName, "hiboss-cli")
        XCTAssertNil(post.sessionId)
        XCTAssertEqual(post.body, "Shipped the progress feed. Migration + 4 endpoints.")
        XCTAssertEqual(post.media, [])
        XCTAssertEqual(post.tags, [])
        XCTAssertEqual(post.createdAt, "2026-08-14T09:00:00Z")
        XCTAssertEqual(post.team, ProgressTeam.fallback(project: "hiboss"))
        XCTAssertEqual(post.likeCount, 0)
        XCTAssertFalse(post.liked)
        XCTAssertNil(post.agentLabel)
        XCTAssertNil(post.model)
    }

    func testDecodesPostWithImage() throws {
        let post = try decodePost([
            "media": [[
                "url": "https://hiboss.example/api/attachments/shot.png",
                "kind": "image",
                "content_type": "image/png",
                "size": 20480,
                "width": 1200,
                "height": 800,
                "alt": "screenshot of the new tab"
            ]],
            "tags": ["release"]
        ])
        XCTAssertEqual(post.media.count, 1)
        let media = try XCTUnwrap(post.media.first)
        XCTAssertEqual(media.kind, .image)
        XCTAssertEqual(media.contentType, "image/png")
        XCTAssertEqual(media.size, 20480)
        XCTAssertEqual(media.width, 1200)
        XCTAssertEqual(media.height, 800)
        XCTAssertNil(media.durationMs)
        XCTAssertNil(media.posterUrl)
        XCTAssertEqual(media.alt, "screenshot of the new tab")
        XCTAssertEqual(post.tags, ["release"])
    }

    func testDecodesPostWithVideoPosterAndDuration() throws {
        let post = try decodePost([
            "session_id": "abc123",
            "media": [[
                "url": "https://hiboss.example/api/attachments/clip.mp4",
                "kind": "video",
                "content_type": "video/mp4",
                "size": 512000,
                "width": 1080,
                "height": 1920,
                "duration_ms": 3200,
                "poster_url": "https://hiboss.example/api/attachments/clip.jpg",
                "alt": "looping demo clip"
            ]],
            "tags": ["demo"]
        ])
        let media = try XCTUnwrap(post.media.first)
        XCTAssertEqual(media.kind, .video)
        XCTAssertEqual(media.durationMs, 3200)
        XCTAssertEqual(media.posterUrl, "https://hiboss.example/api/attachments/clip.jpg")
        XCTAssertEqual(media.width, 1080)
        XCTAssertEqual(media.height, 1920)
        XCTAssertEqual(post.sessionId, "abc123")
    }

    func testDecodesMediaWhenWidthAndHeightAreAbsent() throws {
        let post = try decodePost([
            "media": [[
                "url": "https://hiboss.example/api/attachments/plain.png",
                "kind": "image",
                "content_type": "image/png",
                "size": 1024
            ]]
        ])
        let media = try XCTUnwrap(post.media.first)
        XCTAssertNil(media.width)
        XCTAssertNil(media.height)
        XCTAssertEqual(post.tags, [])
        XCTAssertEqual(post.media.count, 1)
    }

    func testNullMediaAndTagsBecomeEmptyArrays() throws {
        let post = try decodePost(["media": NSNull(), "tags": NSNull()])
        XCTAssertEqual(post.media, [])
        XCTAssertEqual(post.tags, [])
    }

    func testDecodesRegisteredTeam() throws {
        let post = try decodePost([
            "media": [],
            "tags": [],
            "team": [
                "handle": "hiboss",
                "display_name": "HiBoss",
                "avatar_url": "https://hiboss.example/api/progress/teams/hiboss/avatar.svg",
                "registered": true
            ],
            "like_count": 3,
            "liked": true
        ])
        XCTAssertEqual(post.team.handle, "hiboss")
        XCTAssertEqual(post.team.displayName, "HiBoss")
        XCTAssertEqual(post.team.avatarUrl, "https://hiboss.example/api/progress/teams/hiboss/avatar.svg")
        XCTAssertTrue(post.team.registered)
        XCTAssertEqual(post.likeCount, 3)
        XCTAssertTrue(post.liked)
    }

    func testDecodesUnregisteredTeam() throws {
        let post = try decodePost([
            "team": [
                "handle": "payments",
                "display_name": "payments",
                "avatar_url": "https://hiboss.example/api/progress/teams/payments/avatar.svg",
                "registered": false
            ]
        ], project: "payments")
        XCTAssertEqual(post.team.handle, "payments")
        XCTAssertEqual(post.team.displayName, "payments")
        XCTAssertFalse(post.team.registered)
        XCTAssertFalse(post.team.avatarUrl.isEmpty)
    }

    func testDecodesPostWithNoLikes() throws {
        let post = try decodePost([
            "team": [
                "handle": "hiboss",
                "display_name": "hiboss",
                "avatar_url": "https://hiboss.example/api/progress/teams/hiboss/avatar.svg",
                "registered": false
            ]
        ])
        XCTAssertEqual(post.likeCount, 0)
        XCTAssertFalse(post.liked)
        XCTAssertEqual(post.team.displayName, "hiboss")
    }

    func testDecodesAttributionWhenBothPresent() throws {
        let post = try decodePost(["agent_label": "claude-code", "model": "claude-opus-5"])
        XCTAssertEqual(post.agentLabel, "claude-code")
        XCTAssertEqual(post.model, "claude-opus-5")
    }

    func testDecodesAttributionWhenNeitherPresent() throws {
        let post = try decodePost()
        XCTAssertNil(post.agentLabel)
        XCTAssertNil(post.model)
    }

    func testDecodesAttributionWhenOnlyAgentLabelPresent() throws {
        let post = try decodePost(["agent_label": "claude-code", "model": NSNull()])
        XCTAssertEqual(post.agentLabel, "claude-code")
        XCTAssertNil(post.model)
    }

    func testDecodesAttributionWhenOnlyModelPresent() throws {
        let post = try decodePost(["model": "gpt-5.6"])
        XCTAssertNil(post.agentLabel)
        XCTAssertEqual(post.model, "gpt-5.6")
    }

    private func decodePost(_ fields: [String: Any] = [:], project: String = "hiboss") throws -> ProgressPost {
        let common: [String: Any] = [
            "id": "p1",
            "project": project,
            "project_ref": ["id": "project-\(project)", "slug": project, "display_name": project],
            "agent_id": "ak1",
            "agent_name": "hiboss-cli",
            "body": "Shipped the progress feed. Migration + 4 endpoints.",
            "created_at": "2026-08-14T09:00:00Z"
        ]
        let wire = common.merging(fields) { _, new in new }
        let data = try JSONSerialization.data(withJSONObject: wire)
        return try JSONDecoder().decode(ProgressPost.self, from: data)
    }
}
