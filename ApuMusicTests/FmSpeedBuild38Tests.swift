import XCTest
@testable import ApuMusic

/// Captures POST /playbacks headers & JSON body and answers one completed task.
final class FmCreateCaptureStub: URLProtocol {
    static var capturedHeaders: [String: String]?
    static var capturedBody: [String: Any]?
    static var requestCount = 0

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.path.hasSuffix("/playbacks") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.requestCount += 1
        Self.capturedHeaders = request.allHTTPHeaderFields
        if let body = request.httpBody ?? request.httpBodyStream.map({ stream -> Data in
            var data = Data()
            stream.open()
            defer { stream.close() }
            var buf = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                data.append(buf, count: n)
            }
            return data
        }) {
            Self.capturedBody = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        }
        let payload: [String: Any] = [
            "playback": [
                "id": "task-fm-38",
                "status": "completed",
                "audio_url": "/api/v1/playbacks/task-fm-38/audio",
                "format": "mp3",
                "bitrate": 320000,
                "quality": "high",
            ]
        ]
        let data = try! JSONSerialization.data(withJSONObject: payload)
        let response = HTTPURLResponse(
            url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

final class FmSpeedBuild38Tests: XCTestCase {
    override func tearDown() {
        FmCreateCaptureStub.capturedHeaders = nil
        FmCreateCaptureStub.capturedBody = nil
        FmCreateCaptureStub.requestCount = 0
        super.tearDown()
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FmCreateCaptureStub.self]
        return URLSession(configuration: configuration)
    }

    func testFMPrefetchAndForegroundBudgetsSurviveColdUpstream() {
        XCTAssertGreaterThanOrEqual(FmPlaybackPolicy.prefetchCreateTimeoutInterval, 20, "8s create timeout aborted cold prefetches")
        XCTAssertGreaterThanOrEqual(FmPlaybackPolicy.prefetchReadyDeadlineSeconds, 20, "8s ready deadline aborted cold prefetches")
        XCTAssertGreaterThanOrEqual(FmPlaybackPolicy.foregroundCreateTimeoutInterval, 12, "FM create timeout must exceed server 5s primary window plus cold polling")
        XCTAssertGreaterThanOrEqual(FmPlaybackPolicy.foregroundReadyDeadlineSeconds, 15)
    }

    func testFMTargetUsesTitlePlusSingerQueryAndFullMetadata() {
        let track = Track(id: "sp-1", platform: "tencent", song: "Hello", singer: "Adele",
                          album: "21", duration: 235, sourceId: "abc123",
                          selectedId: "tmp--tencent--abc123")
        let fmTarget = PlaybackTarget(track: track, quality: .high, ephemeralSelection: true, forFm: true)
        XCTAssertEqual(fmTarget.query, "Hello Adele")
        XCTAssertEqual(fmTarget.selectedId, "tmp--tencent--abc123")
        let json = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(fmTarget.request)) as? [String: Any]) ?? [:]
        XCTAssertEqual(json["title"] as? String, "Hello")
        XCTAssertEqual(json["artist"] as? String, "Adele")
        XCTAssertEqual(json["album"] as? String, "21")
        XCTAssertEqual((json["duration"] as? NSNumber)?.doubleValue, 235)
        XCTAssertEqual(json["query"] as? String, "Hello Adele")

        // Non-FM keeps the historical payload (no extra title/artist keys).
        let normalTarget = PlaybackTarget(track: track, quality: .high)
        let normalJSON = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(normalTarget.request)) as? [String: Any]) ?? [:]
        XCTAssertEqual(normalJSON["query"] as? String, "Hello")
        XCTAssertNil(normalJSON["title"])
        XCTAssertNil(normalJSON["artist"])
    }

    func testFMCreatePlaybackSendsFmHeaderAndPlainPlaybackDoesNot() async throws {
        let original = MusicAPI.playbackSession
        MusicAPI.playbackSession = makeSession()
        defer { MusicAPI.playbackSession = original }

        let track = Track(id: "sp-2", platform: "tencent", song: "Lemon", singer: "米津玄師",
                          album: "Lemon", duration: 255, sourceId: "0046aZeG1rQCWc",
                          selectedId: "tmp--tencent--0046aZeG1rQCWc")
        _ = try await PlaybackResolver.prepare(track: track, quality: .high, forFm: true)
        XCTAssertEqual(FmCreateCaptureStub.capturedHeaders?["x-mhub-client"], "fm")
        XCTAssertEqual(FmCreateCaptureStub.capturedBody?["query"] as? String, "Lemon 米津玄師")

        _ = try await MusicAPI.createPlayback(
            PlaybackRequest(platform: "tencent", query: "Hello", selectedId: "2138", quality: "high"),
            timeoutInterval: 10)
        XCTAssertNil(FmCreateCaptureStub.capturedHeaders?["x-mhub-client"], "plain non-FM playback keeps no x-mhub-client header")
    }

    func testStaleTaskRevStatusesAreRecognizedForRefreshNotImmediateFailureReport() {
        XCTAssertTrue(FmPlaybackPolicy.isStaleTaskAudioStatus(409))
        XCTAssertTrue(FmPlaybackPolicy.isStaleTaskAudioStatus(404))
        XCTAssertTrue(FmPlaybackPolicy.isStaleTaskAudioStatus(410))
        XCTAssertFalse(FmPlaybackPolicy.isStaleTaskAudioStatus(400))
        XCTAssertFalse(FmPlaybackPolicy.isStaleTaskAudioStatus(500))
        XCTAssertFalse(FmPlaybackPolicy.isStaleTaskAudioStatus(nil))

        let inner = NSError(domain: "TestHTTP", code: 1, userInfo: ["HTTPStatusCode": 409])
        let outer = NSError(domain: NSURLErrorDomain, code: NSURLErrorBadServerResponse, userInfo: [NSUnderlyingErrorKey: inner])
        XCTAssertEqual(FmPlaybackPolicy.httpStatusCode(from: outer), 409)
        XCTAssertEqual(FmPlaybackPolicy.httpStatusCode(from: NSError(domain: "X", code: 1, userInfo: ["HTTPStatusCode": 404])), 404)
        XCTAssertNil(FmPlaybackPolicy.httpStatusCode(from: URLError(.timedOut)))
    }
}
