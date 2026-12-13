import XCTest
@testable import ApuMusic

/// 问题23：后端单次播放预算为 20 秒，POST /playbacks 同步等解析完才返回，
/// 客户端超时必须放宽到 30 秒，否则换源中的慢歌会在客户端先超时。
final class DelayedPlaybackStub: URLProtocol {
    static var delay: TimeInterval = 18
    static var observedTimeoutInterval: TimeInterval = 0
    static var requestCount = 0
    private var cancelled = false

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.path.hasSuffix("/playbacks") ?? false
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.observedTimeoutInterval = request.timeoutInterval
        Self.requestCount += 1
        let delay = Self.delay
        // Block the loader thread until the stubbed backend finally answers,
        // exactly like a cold song whose fallback sources take 18 seconds.
        Thread.sleep(forTimeInterval: delay)
        if cancelled { return }
        let body = Data(#"{"task":{"id":"slow1","status":"completed","audio_url":"https://example.invalid/audio.mp3"}}"#.utf8)
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {
        cancelled = true
    }
}

final class PlaybackTimeout23Tests: XCTestCase {
    func testSlowCreatePlaybackWithinThirtySecondsSucceeds() async throws {
        DelayedPlaybackStub.delay = 18
        DelayedPlaybackStub.requestCount = 0
        DelayedPlaybackStub.observedTimeoutInterval = 0
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DelayedPlaybackStub.self]
        let original = MusicAPI.playbackSession
        MusicAPI.playbackSession = URLSession(configuration: configuration)
        defer { MusicAPI.playbackSession = original }

        let started = Date()
        let response = try await MusicAPI.createPlayback(
            PlaybackRequest(platform: "tencent", query: "慢冷", selectedId: "1", quality: "high"))
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(started), 18)
        XCTAssertEqual(response.task.id, "slow1")
        XCTAssertEqual(response.task.status, "completed")
        XCTAssertEqual(DelayedPlaybackStub.requestCount, 1)
        XCTAssertEqual(DelayedPlaybackStub.observedTimeoutInterval, 30, accuracy: 0.001)
    }

    /// 审核返修：无损 3 秒起播预算必须覆盖创建请求。服务端创建耗时
    /// 6 秒时，prepare 必须在约 3 秒内超时（调用方据此降高品），
    /// 而不是等默认 30 秒创建超时；创建请求的 timeoutInterval 也须为 3。
    func testLosslessOverallBudgetCoversSlowCreate() async throws {
        DelayedPlaybackStub.delay = 6
        DelayedPlaybackStub.requestCount = 0
        DelayedPlaybackStub.observedTimeoutInterval = 0
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DelayedPlaybackStub.self]
        let original = MusicAPI.playbackSession
        MusicAPI.playbackSession = URLSession(configuration: configuration)
        defer { MusicAPI.playbackSession = original }

        let track = Track(id: "slow-lossless", platform: "tencent", song: "慢冷无损", singer: "A",
                          sourceId: "1", selectedId: "1")
        let started = Date()
        do {
            _ = try await PlaybackResolver.prepare(
                track: track, quality: .lossless, createTimeoutInterval: 3,
                statusTimeoutInterval: 4, readyDeadlineSeconds: 3, overallDeadlineSeconds: 3)
            XCTFail("slow create must exhaust the 3s overall budget, not succeed at 6s")
        } catch {
            XCTAssertLessThan(Date().timeIntervalSince(started), 5.5)
            XCTAssertEqual(DelayedPlaybackStub.observedTimeoutInterval, 3, accuracy: 0.001)
        }
    }
}
