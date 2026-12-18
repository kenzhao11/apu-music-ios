import XCTest
@testable import ApuMusic

/// 审核回归：真实 HTTP 503 响应体里的 timeout/temporary 语义必须保留，
/// 不能在 playbackResponse 的状态码分支里先抛 badServerResponse。
final class RetryableHTTPPlaybackStub: URLProtocol {
    static var body = Data()
    static var statusCode = 503
    static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.path.contains("/playbacks") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requestCount += 1
        let response = HTTPURLResponse(
            url: request.url!, statusCode: Self.statusCode, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// FM 误跳歌/卡顿修复回归（与网页 fm.js 对齐）：
/// 没声看门狗 15 秒且从 AVPlayerItem 创建后起算、加载进度增长就重置；
/// 预取/已建 item 有效期 10 分钟；系统自动缓冲；只有真失败才上报 fm/fail。
final class FmPlaybackRobustnessTests: XCTestCase {
    func testNoSoundWatchdogIsFifteenSecondsFromItemCreation() throws {
        XCTAssertEqual(FmPlaybackPolicy.soundWatchdogSeconds, 15, accuracy: 0.001)
        let t0 = ContinuousClock.now
        var tracker = FmWatchdogTracker(now: t0, loadedSeconds: 0)
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(14.9))))
        XCTAssertTrue(tracker.isExpired(at: t0.advanced(by: .seconds(15))))
    }

    func testLoadedTimeRangesGrowthResetsWatchdogInsteadOfSkipping() throws {
        let t0 = ContinuousClock.now
        var tracker = FmWatchdogTracker(now: t0, loadedSeconds: 10)
        // Data keeps arriving at 10s and 20s: each growth pushes the deadline.
        XCTAssertTrue(tracker.recordLoaded(12, at: t0.advanced(by: .seconds(10))))
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(24.9))))
        XCTAssertTrue(tracker.recordLoaded(18, at: t0.advanced(by: .seconds(20))))
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(34.9))))
        XCTAssertTrue(tracker.isExpired(at: t0.advanced(by: .seconds(35))))
        // No growth does not reset.
        XCTAssertFalse(tracker.recordLoaded(18, at: t0.advanced(by: .seconds(36))))
        XCTAssertTrue(tracker.isExpired(at: t0.advanced(by: .seconds(36))))
    }

    func testPrefetchAndPrimedItemTTLIsTenMinutes() {
        XCTAssertEqual(FmPlaybackPolicy.prefetchTTL, .seconds(600))
    }

    func testBufferConfigLetsSystemBufferAndSendUries() {
        XCTAssertEqual(FmPlaybackPolicy.preferredForwardBufferDuration, 0, accuracy: 0.001)
        XCTAssertTrue(FmPlaybackPolicy.automaticallyWaitsToMinimizeStalling)
    }

    func testOnlyRealFailuresAreReportedToFmFail() {
        // 真失败：解析报错、audio error 事件、HTTP 4xx/5xx。
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.resolveError))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.audioError))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.httpStatus(404)))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.httpStatus(503)))
        // 慢、缓冲、超时不上报，避免好歌被踢出池子。
        XCTAssertFalse(FmPlaybackPolicy.shouldReportFmFailure(.timeout))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportFmFailure(.bufferStall))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportFmFailure(.noSoundWatchdog))
    }

    func testItemErrorClassificationSkipsTimeoutsButReportsHttp4xx5xx() {
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(URLError(.timedOut)))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(URLError(.networkConnectionLost)))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(URLError(.cannotConnectToHost)))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportItemFailure(URLError(.badServerResponse)))
        let http503 = NSError(domain: "ApuMusicTest", code: 1, userInfo: ["HTTPStatusCode": 503])
        XCTAssertTrue(FmPlaybackPolicy.shouldReportItemFailure(http503))
        let timeout = PlaybackError.unavailable("读取音频超时。")
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(timeout))
    }

    // 审核回归：明确音频解码错误必须上报，不能因默认分支被过滤。
    func testDecodeErrorsAreReportedAsRealAudioFailures() {
        XCTAssertTrue(FmPlaybackPolicy.shouldReportItemFailure(URLError(.cannotDecodeContentData)))
        let decodeFailed = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.decodeFailed.rawValue)
        XCTAssertTrue(FmPlaybackPolicy.shouldReportItemFailure(decodeFailed))
        let badFormat = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.fileFormatNotRecognized.rawValue)
        XCTAssertTrue(FmPlaybackPolicy.shouldReportItemFailure(badFormat))
        let unknownMedia = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue)
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(unknownMedia), "not every AVFoundation error is a bad track")
    }

    // 审核回归：解析超时/临时未响应不报 fm/fail；解析失败和 HTTP 4xx/5xx 才报。
    func testResolveFailureClassificationSkipsTimeoutsReportsRealErrors() {
        XCTAssertFalse(FmPlaybackPolicy.shouldReportResolveFailure(URLError(.timedOut)))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportResolveFailure(URLError(.cannotConnectToHost)))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportResolveFailure(PlaybackError.unavailable("读取音频超时。")))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportResolveFailure(PlaybackError.unavailable("当前音源暂时未响应")))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportResolveFailure(PlaybackError.unavailable("无法播放当前歌曲")))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportResolveFailure(PlaybackError.unplayable("这首歌暂时无法播放。")))
        let http503 = NSError(domain: "ApuMusicTest", code: 1, userInfo: ["HTTPStatusCode": 503])
        XCTAssertTrue(FmPlaybackPolicy.shouldReportResolveFailure(http503))
    }

    // 审核二轮回归：后端 timeout/temporary 任务不能被抹成普通解析失败。
    func testBackendRetryableTaskKeepsTimeoutSemantics() throws {
        func task(_ json: String) throws -> PlaybackTask {
            try JSONDecoder().decode(PlaybackStatusResponse.self, from: Data(json.utf8)).task
        }
        let cases = [
            #"{"id":"t1","status":"failed","timeout":true}"#,
            #"{"id":"t2","status":"failed","availability_status":"temporary"}"#,
            #"{"id":"t3","status":"retryable"}"#,
        ]
        for json in cases {
            let error = PlaybackResolver.directFallbackFailure(for: try task(json))
            XCTAssertNotNil(error, json)
            XCTAssertFalse(FmPlaybackPolicy.shouldReportResolveFailure(error!), json)
        }
        let definite = try task(#"{"id":"t4","status":"failed","error_code":"unplayable"}"#)
        XCTAssertNil(PlaybackResolver.directFallbackFailure(for: definite))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportResolveFailure(PlaybackError.unavailable("无法播放当前歌曲")))
    }

    // 审核二轮回归：服务端 4xx/5xx 里 timeout=true 的响应不能被当坏歌上报。
    func testTransientNetworkResolveMessageIsNotReported() {
        XCTAssertFalse(FmPlaybackPolicy.shouldReportResolveFailure(
            PlaybackError.unavailable("网络连接不稳定，请稍后重试。")))
    }

    // 审核回归：真实 HTTP 503 + timeout=true 必须走可重试超时语义，不能上报 fm/fail。
    func testHTTP503TimeoutPayloadIsRetryable() async throws {
        RetryableHTTPPlaybackStub.statusCode = 503
        RetryableHTTPPlaybackStub.body = Data(#"{"error_code":"temporary","timeout":true,"detail":"upstream timeout"}"#.utf8)
        RetryableHTTPPlaybackStub.requestCount = 0
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RetryableHTTPPlaybackStub.self]
        let original = MusicAPI.playbackSession
        MusicAPI.playbackSession = URLSession(configuration: configuration)
        defer { MusicAPI.playbackSession = original }

        do {
            _ = try await MusicAPI.createPlayback(
                PlaybackRequest(platform: "tencent", query: "超时歌", selectedId: "1", quality: "high"),
                timeoutInterval: 1)
            XCTFail("503 timeout payload must fail as retryable timeout")
        } catch {
            XCTAssertEqual((error as NSError).domain, NSURLErrorDomain)
            XCTAssertEqual((error as NSError).code, NSURLErrorTimedOut)
            XCTAssertFalse(FmPlaybackPolicy.shouldReportResolveFailure(error))
        }
        XCTAssertEqual(RetryableHTTPPlaybackStub.requestCount, 2, "network retry remains bounded to one retry")
    }

    // 审核回归：真实 HTTP 503 普通错误仍是 HTTP 真失败，应保留上报语义。
    func testHTTP503NonTimeoutPayloadRemainsRealFailure() async throws {
        RetryableHTTPPlaybackStub.statusCode = 503
        RetryableHTTPPlaybackStub.body = Data(#"{"error_code":"upstream_error","detail":"server error"}"#.utf8)
        RetryableHTTPPlaybackStub.requestCount = 0
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RetryableHTTPPlaybackStub.self]
        let original = MusicAPI.playbackSession
        MusicAPI.playbackSession = URLSession(configuration: configuration)
        defer { MusicAPI.playbackSession = original }

        do {
            _ = try await MusicAPI.createPlayback(
                PlaybackRequest(platform: "tencent", query: "坏歌", selectedId: "1", quality: "high"),
                timeoutInterval: 1)
            XCTFail("ordinary 503 must fail")
        } catch {
            XCTAssertTrue(FmPlaybackPolicy.shouldReportResolveFailure(error))
        }
        XCTAssertEqual(RetryableHTTPPlaybackStub.requestCount, 2)
    }

    // 审核回归：30 秒起播硬截止也必须被 loadedTimeRanges 的增长重置。
    func testStartupDeadlineResetsWhenLoadedRangesKeepGrowing() {
        let t0 = ContinuousClock.now
        var tracker = FmWatchdogTracker(now: t0, loadedSeconds: 0, timeout: FmPlaybackPolicy.startupTimeoutDuration)
        XCTAssertEqual(FmPlaybackPolicy.startupTimeoutDuration, .seconds(30))
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(29.9))))
        XCTAssertTrue(tracker.recordLoaded(5, at: t0.advanced(by: .seconds(10))))
        XCTAssertTrue(tracker.recordLoaded(12, at: t0.advanced(by: .seconds(20))))
        XCTAssertTrue(tracker.recordLoaded(20, at: t0.advanced(by: .seconds(25))))
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(54.9))), "30s fixed deadline must not kill a buffering track")
        XCTAssertTrue(tracker.isExpired(at: t0.advanced(by: .seconds(55))))
    }
}
