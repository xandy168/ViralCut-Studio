import XCTest
@testable import ViralCutVideoGen
@testable import ViralCutEditsBridge
@testable import ViralCutYouTube

final class IntegrationSerializationTests: XCTestCase {
    func testMuseVideo2PayloadMatchesOfficialJSONContract() {
        let req = VideoGenerationRequest(
            mode: .imageToVideo,
            prompt: "A drone flying over Taipei 101 at sunset",
            durationSeconds: 12,
            ratio: .vertical9x16,
            referenceImageDataURLs: ["data:image/png;base64,AAAA"],
            safetyIdentifier: "user-hash-123"
        )
        let payload = MuseVideo2Client.buildPayload(from: req)
        XCTAssertEqual(payload["model"] as? String, "muse-video-2.0")
        XCTAssertEqual(payload["duration"] as? Int, 12)
        XCTAssertEqual(payload["ratio"] as? String, "9:16")
        XCTAssertEqual(payload["resolution"] as? String, "720p")
        XCTAssertEqual(payload["safety_identifier"] as? String, "user-hash-123")
        XCTAssertEqual((payload["reference_images"] as? [[String: String]])?.count, 1)
    }

    func testMuseVideo2DurationClampsToOfficialRange() {
        let short = MuseVideo2Client.buildPayload(from: VideoGenerationRequest(prompt: "x", durationSeconds: 1))
        let long = MuseVideo2Client.buildPayload(from: VideoGenerationRequest(prompt: "x", durationSeconds: 99))
        XCTAssertEqual(short["duration"] as? Int, 4)
        XCTAssertEqual(long["duration"] as? Int, 30)
    }

    func testEditsMCPParsesSSEEnvelope() throws {
        let sse = """
        event: message
        data: {"jsonrpc":"2.0","id":1,"result":{"tools":[{"name":"open_project","description":"Open"}]}}
        """.data(using: .utf8)!
        let parsed = try EditsMCPClient.extractJSONObject(from: sse)
        let result = parsed["result"] as? [String: Any]
        let tools = result?["tools"] as? [[String: Any]]
        XCTAssertEqual(tools?.first?["name"] as? String, "open_project")
    }

    func testDesktopOAuthLoopbackCallbackParsing() {
        let okReq = "GET /oauth2redirect?state=abc123&code=4/0AY0e-g7 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertEqual(YouTubeOAuthManager.parseCallbackRequest(okReq, expectedState: "abc123"), .code("4/0AY0e-g7"))

        let faviconReq = "GET /favicon.ico HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        XCTAssertEqual(YouTubeOAuthManager.parseCallbackRequest(faviconReq, expectedState: "abc123"), .ignored)

        let badState = "GET /oauth2redirect?state=wrong&code=123 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        if case .failure = YouTubeOAuthManager.parseCallbackRequest(badState, expectedState: "abc123") {
            return
        }
        XCTFail("Expected state mismatch failure")
    }
}
