import XCTest
@testable import ApuMusic

/// URLProtocol stub that records FM POST requests (headers + body) and answers 200.
final class FmOriginStub: URLProtocol {
    struct Recorded {
        var path: String
        var host: String
        var origin: String?
        var body: String
    }

    static var recorded: [Recorded] = []
    static var responseBody = Data(#"{"ok":true,"accepted":1}"#.utf8)
    static var statusCode = 200

    override class func canInit(with request: URLRequest) -> Bool {
        request.url?.path.contains("/api/v1/fm/") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        var body = ""
        if let data = request.httpBody {
            body = String(decoding: data, as: UTF8.self)
        } else if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 1024)
            while stream.hasBytesAvailable {
                let n = stream.read(&buffer, maxLength: buffer.count)
                if n <= 0 { break }
                data.append(buffer, count: n)
            }
            stream.close()
            body = String(decoding: data, as: UTF8.self)
        }
        let url = request.url!
        Self.recorded.append(.init(
            path: url.path, host: url.host ?? "",
            origin: request.value(forHTTPHeaderField: "Origin"), body: body))
        let response = HTTPURLResponse(url: url, statusCode: Self.statusCode, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.responseBody)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

/// build30: 发现页场景/语种过滤、FM 写接口 Origin、播放事件、本周黑胶口径与对齐。
final class Build30DiscoverTests: XCTestCase {
    private func poolTrack(id: String, mood: String = "", tempo: String = "", lang: String = "") throws -> FmPoolTrack {
        let json = """
        {"spotify_id":"\(id)","title":"T","artist":"A","platform":"tencent","source_id":"src-\(id)","mood":"\(mood)","tempo":"\(tempo)","lang":"\(lang)"}
        """
        return try JSONDecoder().decode(FmPoolTrack.self, from: Data(json.utf8))
    }

    private func weeklyTrack(id: String, platform: String? = "tencent", sourceID: String? = "src", duration: Double = 200) -> FmWeeklyTrack {
        FmWeeklyTrack(spotifyID: id, title: "歌 \(id)", artist: "歌手", album: "专辑",
                      platform: platform, sourceID: sourceID, cover: nil, duration: duration)
    }

    // MARK: - 场景 / 语种

    func testSceneFilterThreeRulesMatchWebsite() {
        // 深夜 = mood 安静或放松，或 tempo 慢
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "安静", tempo: "中", scene: .night))
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "放松", tempo: "快", scene: .night))
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "伤感", tempo: "慢", scene: .night))
        XCTAssertFalse(FmChannelFilter.trackInScene(mood: "燃", tempo: "中", scene: .night))
        // 写代码 = tempo 中，且 mood 不是伤感
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "欢快", tempo: "中", scene: .code))
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: nil, tempo: "中", scene: .code))
        XCTAssertFalse(FmChannelFilter.trackInScene(mood: "伤感", tempo: "中", scene: .code))
        XCTAssertFalse(FmChannelFilter.trackInScene(mood: "安静", tempo: "慢", scene: .code))
        // 通勤 = mood 燃或欢快，或 tempo 快
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "燃", tempo: "慢", scene: .commute))
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "欢快", tempo: "中", scene: .commute))
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "安静", tempo: "快", scene: .commute))
        XCTAssertFalse(FmChannelFilter.trackInScene(mood: "放松", tempo: "慢", scene: .commute))
        // 全部
        XCTAssertTrue(FmChannelFilter.trackInScene(mood: "", tempo: "", scene: .all))
    }

    func testLangChipCombinationFiltersSceneAndLanguageTogether() throws {
        let pool = [
            try poolTrack(id: "1", mood: "安静", tempo: "慢", lang: "国"),
            try poolTrack(id: "2", mood: "安静", tempo: "慢", lang: "英"),
            try poolTrack(id: "3", mood: "燃", tempo: "快", lang: "国"),
            try poolTrack(id: "4", mood: "放松", tempo: "中", lang: "粤"),
            try poolTrack(id: "5", mood: "伤感", tempo: "中", lang: "国")
        ]
        let nightMandarin = pool.filter { FmChannelFilter.matches($0, scene: .night, lang: .mandarin) }.map(\.spotifyID)
        XCTAssertEqual(nightMandarin, ["1"])
        let nightAll = pool.filter { FmChannelFilter.matches($0, scene: .night, lang: .all) }.map(\.spotifyID)
        XCTAssertEqual(Set(nightAll), Set(["1", "2", "4"]))
        let allCantonese = pool.filter { FmChannelFilter.matches($0, scene: .all, lang: .cantonese) }.map(\.spotifyID)
        XCTAssertEqual(allCantonese, ["4"])
        let allEnglish = pool.filter { FmChannelFilter.matches($0, scene: .all, lang: .english) }.map(\.spotifyID)
        XCTAssertEqual(allEnglish, ["2"])
        XCTAssertEqual(FmLang.allCases.map(\.rawValue), ["all", "国", "粤", "英", "韩", "日", "其他"])
    }

    func testChannelCombinationUnderFiveIsRejectedAndKeepsPreviousSelection() throws {
        let pool = [
            try poolTrack(id: "1", mood: "安静", tempo: "慢", lang: "国"),
            try poolTrack(id: "2", mood: "安静", tempo: "慢", lang: "国"),
            try poolTrack(id: "3", mood: "安静", tempo: "慢", lang: "国"),
            try poolTrack(id: "4", mood: "安静", tempo: "慢", lang: "国"),
            try poolTrack(id: "5", mood: "安静", tempo: "慢", lang: "国"),
            try poolTrack(id: "6", mood: "燃", tempo: "快", lang: "韩"),
            try poolTrack(id: "7", mood: "燃", tempo: "快", lang: "韩")
        ]
        let current = FmChannel(scene: .night, lang: .mandarin)
        // 通勤+韩语只有 2 首 < 5：拒绝并保持原选择。
        let rejected = FmChannelPolicy.decide(current: current,
                                              candidate: FmChannel(scene: .commute, lang: .korean),
                                              pool: pool)
        XCTAssertFalse(rejected.accepted)
        XCTAssertEqual(rejected.channel, current)
        XCTAssertEqual(rejected.message, "这个组合歌太少")
        // 深夜+国语 5 首：接受。
        let accepted = FmChannelPolicy.decide(current: current,
                                              candidate: FmChannel(scene: .night, lang: .mandarin),
                                              pool: pool)
        XCTAssertTrue(accepted.accepted)
        XCTAssertNil(accepted.message)

        // 选择存 UserDefaults 往返。
        let suite = "fmChannelTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        FmChannelStore.save(FmChannel(scene: .commute, lang: .cantonese), defaults: defaults)
        XCTAssertEqual(FmChannelStore.load(defaults: defaults), FmChannel(scene: .commute, lang: .cantonese))
    }

    // MARK: - 本周黑胶口径

    func testWeeklyListenedUsesHeardCountNotProgressIndex() {
        let tracks = (0..<30).map { weeklyTrack(id: "w\($0)") }
        let entry = FmWeeklyEntry(
            week: "2026-12-14", title: "深夜·伤感的国语", trackIDs: tracks.map(\.spotifyID),
            covers: nil, coverURL: "/api/v1/fm/weekly/cover?week=2026-12-14",
            progressIndex: 22, heardCount: 7, heardFlags: Array(repeating: false, count: 30),
            completed: false, completedAt: nil, total: 30, isCurrent: true, tracks: tracks)
        XCTAssertEqual(FmWeeklyView.listenedCount(entry), 7)
        XCTAssertEqual(FmWeeklyView.dateRange("2026-12-14"), "12月14日–20日")
        XCTAssertEqual(FmWeeklyView.minutes(entry), Int((Double(30 * 200) / 60).rounded()))
    }

    func testWeeklyFiltersUnmappedTracksAndKeepsHeardFlagsAligned() {
        let tracks = [
            weeklyTrack(id: "0", platform: "tencent", sourceID: "s0"),
            weeklyTrack(id: "1", platform: "", sourceID: "s1"),
            weeklyTrack(id: "2", platform: "tencent", sourceID: ""),
            weeklyTrack(id: "3", platform: "netease", sourceID: "s3")
        ]
        let entry = FmWeeklyEntry(
            week: "2026-12-14", title: "T", trackIDs: tracks.map(\.spotifyID),
            covers: nil, coverURL: nil, progressIndex: 0, heardCount: 2,
            heardFlags: [false, true, false, true], completed: false, completedAt: nil,
            total: 4, isCurrent: true, tracks: tracks)
        let visible = FmWeeklyView.visibleTracks(entry)
        XCTAssertEqual(visible.map(\.track.id), ["0", "3"])
        XCTAssertEqual(visible.map(\.originalIndex), [0, 3])
        // heard_flags[1]/[2] 属于被过滤掉的歌，不能顶到第 3 首身上；第 4 首仍是 true。
        XCTAssertEqual(visible.map(\.heard), [false, true])
        XCTAssertEqual(visible[0].track.platform, "tencent")
        XCTAssertEqual(visible[0].track.sourceId, "s0")
        XCTAssertEqual(visible[0].track.selectedId, "tmp--tencent--s0")
        // 从第一首没听过的歌开始
        XCTAssertEqual(FmWeeklyView.firstUnheardIndex(visible), 0)
        let allHeard = [FmWeeklyVisibleTrack(track: visible[0].track, heard: true, originalIndex: 0),
                        FmWeeklyVisibleTrack(track: visible[1].track, heard: true, originalIndex: 3)]
        XCTAssertEqual(FmWeeklyView.firstUnheardIndex(allHeard), 0)
    }

    func testWeeklyCacheRoundTripsResponse() throws {
        let suite = "fmWeeklyCacheTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertNil(FmWeeklyCache.load(defaults: defaults))
        let tracks = [weeklyTrack(id: "a")]
        let response = FmWeeklyResponse(
            week: "2026-12-14",
            current: FmWeeklyEntry(week: "2026-12-14", title: "标题", trackIDs: ["a"], covers: nil,
                                   coverURL: "/api/v1/fm/weekly/cover?week=2026-12-14",
                                   progressIndex: 0, heardCount: 1, heardFlags: [true],
                                   completed: false, completedAt: nil, total: 1, isCurrent: true,
                                   tracks: tracks),
            weeks: [])
        FmWeeklyCache.save(response, defaults: defaults)
        let loaded = try XCTUnwrap(FmWeeklyCache.load(defaults: defaults))
        XCTAssertEqual(loaded.current?.title, "标题")
        XCTAssertEqual(loaded.current?.heardCount, 1)
        XCTAssertEqual(loaded.current?.heardFlags, [true])
        XCTAssertEqual(loaded.current?.coverURL, "/api/v1/fm/weekly/cover?week=2026-12-14")
    }

    // MARK: - 播放事件

    func testStartedEventSentOncePerSoundingTrack() {
        var tracker = FmStartedTracker()
        let a = UUID()
        XCTAssertFalse(tracker.shouldSendStarted(selection: a, position: 0))
        XCTAssertTrue(tracker.shouldSendStarted(selection: a, position: 0.2))
        XCTAssertFalse(tracker.shouldSendStarted(selection: a, position: 11))
        XCTAssertFalse(tracker.shouldSendStarted(selection: a, position: 29))
        let b = UUID()
        XCTAssertFalse(tracker.shouldSendStarted(selection: b, position: 0))
        XCTAssertTrue(tracker.shouldSendStarted(selection: b, position: 0.1))
        XCTAssertFalse(tracker.shouldSendStarted(selection: b, position: 0.3))
    }

    @MainActor
    func testFmEventQueueBatchesMax20AndRetriesFailedBatch() async {
        let suite = "fmEventQueueTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var attempts = 0
        var batches: [[FmPlayEvent]] = []
        let queue = FmEventQueue(defaults: defaults) { batch in
            attempts += 1
            if attempts == 1 { throw URLError(.notConnectedToInternet) }
            batches.append(batch)
        }
        let events = (0..<45).map { FmPlayEvent(spotifyID: "id\($0)", event: .started) }
        events.forEach { queue.enqueue($0) }
        XCTAssertEqual(queue.pending.count, 45)
        // 第一次失败：全部保留（断网本地队列），不丢。
        await queue.flush()
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(queue.pending.count, 45)
        XCTAssertTrue(batches.isEmpty)
        // 恢复后合并补发：每批最多 20 条。
        await queue.flush()
        XCTAssertEqual(batches.map(\.count), [20, 20, 5])
        XCTAssertEqual(batches.flatMap { $0 }, events)
        XCTAssertTrue(queue.pending.isEmpty)
        // 再入队只发新增，其他事件名只允许三种。
        XCTAssertEqual(FmPlayEventName.allCases.map(\.rawValue), ["started", "completed", "manual_skip_early"])
        queue.enqueue(FmPlayEvent(spotifyID: "z", event: .completed))
        await queue.flush()
        XCTAssertEqual(batches.last, [FmPlayEvent(spotifyID: "z", event: .completed)])
    }

    // MARK: - Origin

    func testFmPostRequestsCarryOriginMatchingHost() async throws {
        FmOriginStub.recorded = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FmOriginStub.self]
        let original = MusicAPI.apiSession
        MusicAPI.apiSession = URLSession(configuration: configuration)
        defer { MusicAPI.apiSession = original }

        _ = await MusicAPI.reportFmFailure(spotifyID: "abc", reason: "resolve_failed")
        try await MusicAPI.sendFmEvents([FmPlayEvent(spotifyID: "abc", event: .started)])

        let fail = try XCTUnwrap(FmOriginStub.recorded.first { $0.path.hasSuffix("/fm/fail") })
        let events = try XCTUnwrap(FmOriginStub.recorded.first { $0.path.hasSuffix("/fm/events") })
        let expectedOrigin = MusicAPI.originString(forBase: MusicAPI.base)
        for record in [fail, events] {
            XCTAssertEqual(record.origin, expectedOrigin, "Origin 应等于 API base 的 scheme+host")
            let url = URL(string: "https://placeholder")!
            var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            parts.host = record.host
            parts.scheme = URLComponents(url: try MusicAPI.endpoint("fm/events"), resolvingAgainstBaseURL: false)?.scheme
            XCTAssertEqual(record.origin, MusicAPI.originString(forBase: parts.url!), "Origin 与请求 host 不一致")
        }
        XCTAssertTrue(events.body.contains("\"spotify_id\":\"abc\""))
        XCTAssertTrue(events.body.contains("\"event\":\"started\""))

        // 换域名/端口时 Origin 跟着 base 变，不写死。
        XCTAssertEqual(MusicAPI.originString(forBase: URL(string: "https://kenmusic.kdns.fr/api/v1")!),
                       "https://kenmusic.kdns.fr")
        XCTAssertEqual(MusicAPI.originString(forBase: URL(string: "http://127.0.0.1:18765/api/v1")!),
                       "http://127.0.0.1:18765")
        XCTAssertEqual(MusicAPI.originString(forBase: URL(string: "https://other.example:8443/api/v1")!),
                       "https://other.example:8443")
    }

    // MARK: - 审核回归：previous 手动切歌 & Wi-Fi 恢复补发

    @MainActor
    func testPreviousWithinThirtySecondsReportsManualSkipEarly() async throws {
        let suite = "fmPreviousTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        // 发送端始终失败：只验证事件已进入本地队列（断网也不丢）。
        let queue = FmEventQueue(defaults: defaults) { _ in throw URLError(.notConnectedToInternet) }
        let player = Player(fmEventQueue: queue, monitorNetwork: false)
        let first = Track(id: "prev-first-\(UUID().uuidString)", platform: "tencent", song: "第一首", singer: "歌手", sourceId: "src-first")
        let second = Track(id: "prev-second-\(UUID().uuidString)", platform: "tencent", song: "第二首", singer: "歌手", sourceId: "src-second")
        player.seedFmStateForTesting(tracks: [first, second], currentIndex: 1, position: 1)
        // 前 30 秒内按「上一首」= 手动切歌，应上报 manual_skip_early。
        await player.previous(prepare: false)
        XCTAssertTrue(queue.pending.contains(FmPlayEvent(spotifyID: second.id, event: .manualSkipEarly)),
                      "FM 前 30 秒按上一首必须上报 manual_skip_early，实际队列：\(queue.pending)")
    }

    @MainActor
    func testWifiReconnectFlushesQueuedFmEventsWhenExpensiveStaysFalse() async throws {
        let suite = "fmNetworkRecoveryTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var allowSend = false
        var batches: [[FmPlayEvent]] = []
        let queue = FmEventQueue(defaults: defaults) { batch in
            guard allowSend else { throw URLError(.notConnectedToInternet) }
            batches.append(batch)
        }
        let player = Player(fmEventQueue: queue, monitorNetwork: false)
        // Wi-Fi 断开：路径不通，但 expensiveNetwork 始终为 false。
        player.handleNetworkPath(satisfied: false, expensive: false)
        let event = FmPlayEvent(spotifyID: "wifi-reconnect", event: .started)
        queue.enqueue(event)
        await queue.flush()
        XCTAssertEqual(queue.pending, [event])
        // Wi-Fi 恢复：expensive 仍是 false，也必须触发补发。
        allowSend = true
        player.handleNetworkPath(satisfied: true, expensive: false)
        for _ in 0..<200 {
            if queue.pending.isEmpty { break }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(batches, [[event]], "Wi-Fi 恢复后应补发本地队列，实际批次：\(batches)")
        XCTAssertTrue(queue.pending.isEmpty)
    }

    // MARK: - 审查返修：事件队列永久/暂时错误、本地校验、300 上限

    @MainActor
    func testFmEventQueueDropsPermanent400BatchAndContinues() async {
        let suite = "fmEventQueuePermanent400.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var attempts = 0
        var delivered: [[FmPlayEvent]] = []
        let queue = FmEventQueue(defaults: defaults) { batch in
            attempts += 1
            if attempts == 1 { throw FmEventsHTTPError(statusCode: 400) }
            delivered.append(batch)
        }
        let events = (0..<25).map { FmPlayEvent(spotifyID: "event-\($0)", event: .started) }
        events.forEach { queue.enqueue($0) }
        await queue.flush()
        XCTAssertEqual(attempts, 2, "第一批 400 应被丢弃并继续发第二批")
        XCTAssertEqual(delivered, [Array(events[20...])])
        XCTAssertTrue(queue.pending.isEmpty)
    }

    @MainActor
    func testFmEventQueueDropsAllPermanentHTTPErrors() async {
        for status in [400, 404, 413, 422] {
            let suite = "fmEventQueuePermanent\(status).\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let queue = FmEventQueue(defaults: defaults) { _ in
                throw FmEventsHTTPError(statusCode: status)
            }
            queue.enqueue(FmPlayEvent(spotifyID: "bad-\(status)", event: .started))
            await queue.flush()
            XCTAssertTrue(queue.pending.isEmpty, "\(status) 是永久错误，应丢弃本批")
        }
    }

    @MainActor
    func testFmEventQueueRetainsBatchOnTemporaryHTTPErrors() async {
        for status in [403, 429, 500, 503] {
            let suite = "fmEventQueueTemporary\(status).\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            var attempts = 0
            let queue = FmEventQueue(defaults: defaults) { _ in
                attempts += 1
                throw FmEventsHTTPError(statusCode: status)
            }
            let event = FmPlayEvent(spotifyID: "retry-\(status)", event: .started)
            queue.enqueue(event)
            await queue.flush()
            XCTAssertEqual(attempts, 1)
            XCTAssertEqual(queue.pending, [event], "\(status) 是暂时错误，应保留队列等下次补发")
        }
    }

    func testSendFmEventsCarriesHTTPStatusCodeInError() async {
        FmOriginStub.recorded = []
        FmOriginStub.statusCode = 400
        defer {
            FmOriginStub.statusCode = 200
        }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FmOriginStub.self]
        let original = MusicAPI.apiSession
        MusicAPI.apiSession = URLSession(configuration: configuration)
        defer { MusicAPI.apiSession = original }

        do {
            try await MusicAPI.sendFmEvents([FmPlayEvent(spotifyID: "bad", event: .started)])
            XCTFail("HTTP 400 应抛错")
        } catch let error as FmEventsHTTPError {
            XCTAssertEqual(error.statusCode, 400)
        } catch {
            XCTFail("sendFmEvents 应把 HTTP 状态码带出来，实际：\(error)")
        }
    }

    @MainActor
    func testFmEventQueueRejectsInvalidEventsAndKeepsNewest300() {
        let suite = "fmEventQueueValidation.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let queue = FmEventQueue(defaults: defaults) { _ in }
        queue.enqueue(FmPlayEvent(spotifyID: "", event: .started))
        queue.enqueue(FmPlayEvent(spotifyID: "   ", event: .started))
        queue.enqueue(FmPlayEvent(spotifyID: "tmp--tencent--src", event: .started))
        queue.enqueue(FmPlayEvent(spotifyID: "valid", event: .completed))
        queue.enqueue(FmPlayEvent(spotifyID: "valid-skip", event: .manualSkipEarly))
        XCTAssertEqual(queue.pending, [
            FmPlayEvent(spotifyID: "valid", event: .completed),
            FmPlayEvent(spotifyID: "valid-skip", event: .manualSkipEarly)
        ])

        let capSuite = "fmEventQueueCap.\(UUID().uuidString)"
        let capDefaults = UserDefaults(suiteName: capSuite)!
        defer { capDefaults.removePersistentDomain(forName: capSuite) }
        let capped = FmEventQueue(defaults: capDefaults) { _ in }
        for i in 0..<310 {
            capped.enqueue(FmPlayEvent(spotifyID: "cap-\(i)", event: .started))
        }
        XCTAssertEqual(capped.pending.count, 300)
        XCTAssertEqual(capped.pending.first?.spotifyID, "cap-10")
        XCTAssertEqual(capped.pending.last?.spotifyID, "cap-309")
        XCTAssertEqual(FmEventQueue(defaults: capDefaults) { _ in }.pending.count, 300)
    }

    // MARK: - 审查返修：started 成功后本地周唱片更新

    @MainActor
    func testDeliveredStartedMarksWeeklyRowHeardAndIncrementsCount() async throws {
        let suite = "fmWeeklyLocalMark.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let tracks = [
            weeklyTrack(id: "w0", platform: "tencent", sourceID: "s0"),
            weeklyTrack(id: "w1", platform: "", sourceID: "s1"),
            weeklyTrack(id: "w2", platform: "tencent", sourceID: "s2")
        ]
        let entry = FmWeeklyEntry(
            week: "2026-12-14", title: "T", trackIDs: tracks.map(\.spotifyID),
            covers: nil, coverURL: nil, progressIndex: 0, heardCount: 0,
            heardFlags: [false, false, false], completed: false, completedAt: nil,
            total: 3, isCurrent: true, tracks: tracks)
        FmWeeklyCache.save(FmWeeklyResponse(week: "2026-12-14", current: entry, weeks: []),
                           defaults: defaults)

        let queue = FmEventQueue(defaults: defaults) { _ in }
        queue.enqueue(FmPlayEvent(spotifyID: "w2", event: .started))
        await queue.flush()

        var updated = try XCTUnwrap(FmWeeklyCache.load(defaults: defaults))
        var current = try XCTUnwrap(updated.current)
        XCTAssertEqual(FmWeeklyView.listenedCount(current), 1)
        let visible = FmWeeklyView.visibleTracks(current)
        XCTAssertEqual(visible.first { $0.originalIndex == 2 }?.heard, true,
                       "started 发送成功后，对应 originalIndex 的行应标成已听")
        XCTAssertEqual(visible.first { $0.originalIndex == 0 }?.heard, false)

        // 同一行重复 started 不重复加 heard_count。
        queue.enqueue(FmPlayEvent(spotifyID: "w2", event: .started))
        await queue.flush()
        updated = try XCTUnwrap(FmWeeklyCache.load(defaults: defaults))
        current = try XCTUnwrap(updated.current)
        XCTAssertEqual(FmWeeklyView.listenedCount(current), 1)
    }

    @MainActor
    func testFailedStartedDoesNotMarkWeeklyRowHeard() async throws {
        let suite = "fmWeeklyLocalNoMark.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let tracks = [weeklyTrack(id: "fail-0", platform: "tencent", sourceID: "s0")]
        let entry = FmWeeklyEntry(
            week: "2026-12-14", title: "T", trackIDs: ["fail-0"],
            covers: nil, coverURL: nil, progressIndex: 0, heardCount: 0,
            heardFlags: [false], completed: false, completedAt: nil,
            total: 1, isCurrent: true, tracks: tracks)
        FmWeeklyCache.save(FmWeeklyResponse(week: "2026-12-14", current: entry, weeks: []),
                           defaults: defaults)
        let queue = FmEventQueue(defaults: defaults) { _ in throw URLError(.notConnectedToInternet) }
        queue.enqueue(FmPlayEvent(spotifyID: "fail-0", event: .started))
        await queue.flush()
        let updated = try XCTUnwrap(FmWeeklyCache.load(defaults: defaults))
        let current = try XCTUnwrap(updated.current)
        XCTAssertEqual(FmWeeklyView.listenedCount(current), 0)
        XCTAssertEqual(FmWeeklyView.visibleTracks(current).first?.heard, false)
        XCTAssertEqual(queue.pending.count, 1)
    }

    // MARK: - 审查返修：周唱片最后一首失败不能算听完

    @MainActor
    func testWeeklyLastTrackFailureStopsWithoutFinishedState() {
        let first = Track(id: "weekly-fail-1", platform: "tencent", song: "第一首", singer: "歌手", sourceId: "s1")
        let last = Track(id: "weekly-fail-2", platform: "tencent", song: "最后一首", singer: "歌手", sourceId: "s2")
        let player = Player(monitorNetwork: false)
        player.seedWeeklyStateForTesting(tracks: [first, last], currentIndex: 1, week: "2026-12-14")
        player.simulateWeeklyPlaybackExhaustedFailureForTesting()

        XCTAssertFalse(player.weeklyCompleted, "解析失败导致的结束不能显示本周唱片听完了")
        XCTAssertTrue(player.weeklyActive)
        XCTAssertTrue(player.fmActive)
        XCTAssertTrue(player.playbackFailed)
        XCTAssertEqual(player.playbackMessage, "1 首暂时放不了")
        XCTAssertFalse(player.playbackMessage.contains("听完"))
        XCTAssertTrue(player.queue.isEmpty)
    }

    // MARK: - 线上 started 验收（仅 APU_LIVE_FM_CHECK=1 的 dispatch 跑真实请求）

    func testLiveStartedEventChangesWeeklyHeardCountWhenRequested() async throws {
        guard ProcessInfo.processInfo.environment["APU_LIVE_FM_CHECK"] == "1" else { return }
        let before = try await MusicAPI.fmWeekly()
        let current = try XCTUnwrap(before.current)
        let flags = current.heardFlags ?? []
        let idx = current.tracks.indices.first { i in i < flags.count ? !flags[i] : true } ?? 0
        let target = current.tracks[idx]
        let beforeCount = FmWeeklyView.listenedCount(current)
        try await MusicAPI.sendFmEvents([FmPlayEvent(spotifyID: target.spotifyID, event: .started)])
        let after = try await MusicAPI.fmWeekly()
        let afterEntry = try XCTUnwrap(after.current)
        let afterCount = FmWeeklyView.listenedCount(afterEntry)
        XCTAssertGreaterThan(afterCount, beforeCount,
                             "started spotify_id=\(target.spotifyID) 后本周已听应增加：\(beforeCount) -> \(afterCount)")
    }
}
