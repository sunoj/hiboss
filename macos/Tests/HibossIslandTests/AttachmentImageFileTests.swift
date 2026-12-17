// Covers the attachment image cache behind the in-app viewer: one download per URL, a forced
// reload on Retry, and no cached file from a failed response.
// Dependencies: XCTest, Foundation and an in-memory URLProtocol.

import Foundation
import XCTest
@testable import HibossIsland

final class AttachmentImageFileTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AttachmentStub.self]
        session = URLSession(configuration: config)
        AttachmentStub.reset()
    }

    override func tearDown() { session.invalidateAndCancel() }

    private func url() -> URL { URL(string: "https://files.example/\(UUID().uuidString).png")! }

    func testDownloadsOnceAndReloadsOnRetry() async throws {
        let url = url()
        defer { try? FileManager.default.removeItem(at: AttachmentImageFile.path(for: url)) }
        AttachmentStub.body = Data("first".utf8)
        let first = try await AttachmentImageFile.local(for: url, session: session)
        AttachmentStub.body = Data("second".utf8)
        let cached = try await AttachmentImageFile.local(for: url, session: session)
        XCTAssertEqual(first, cached)
        XCTAssertEqual(try Data(contentsOf: cached), Data("first".utf8))
        XCTAssertEqual(AttachmentStub.requests, 1)
        let reloaded = try await AttachmentImageFile.local(for: url, reload: true, session: session)
        XCTAssertEqual(try Data(contentsOf: reloaded), Data("second".utf8))
        XCTAssertEqual(AttachmentStub.requests, 2)
    }

    func testFailedResponseLeavesNoCachedFile() async throws {
        let url = url()
        AttachmentStub.status = 404
        do {
            _ = try await AttachmentImageFile.local(for: url, session: session)
            XCTFail("a 404 must not produce a file")
        } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: AttachmentImageFile.path(for: url).path))
    }

    func testLocalFilesAreUsedInPlace() async throws {
        let file = URL(fileURLWithPath: "/tmp/example.png")
        let local = try await AttachmentImageFile.local(for: file, session: session)
        XCTAssertEqual(local, file)
        XCTAssertEqual(AttachmentStub.requests, 0)
    }
}

private final class AttachmentStub: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var requests = 0

    static func reset() { body = Data(); status = 200; requests = 0 }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests += 1
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
