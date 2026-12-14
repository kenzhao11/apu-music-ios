import QuartzCore
import XCTest
@testable import ApuMusic

/// 网站版 FM（fm.js）对齐 iOS：池子字段、ephemeral selected_id、洗牌不重复、
/// FM 解析短超时（8 秒，不沿用老问题 23 的 30 秒）。
final class ApuFmTests: XCTestCase {
    private func makePoolTrack() throws -> FmPoolTrack {
        let json = #"{"spotify_id":"abc123","title":"靠近一點點","artist":"梁心頤","album":"惡作劇之吻","duration":213,"cover":"https://example.invalid/c.jpg","platform":"tencent","source_id":"0043mCuA40bdtr","tier":"A"}"#
        return try JSONDecoder().decode(FmPoolTrack.self, from: Data(json.utf8))
    }

    func testFmPoolDecodesWebsiteTrackFields() throws {
        let track = try makePoolTrack()
        XCTAssertEqual(track.spotifyID, "abc123")
        XCTAssertEqual(track.title, "靠近一點點")
        XCTAssertEqual(track.artist, "梁心頤")
        XCTAssertEqual(track.platform, "tencent")
        XCTAssertEqual(track.sourceID, "0043mCuA40bdtr")
        XCTAssertEqual(track.duration, 213)
    }

    func testFmTrackConversionUsesEphemeralSelectedIDLikeTheWebsite() throws {
        let track = try makePoolTrack().asTrack
        XCTAssertEqual(track.id, "abc123")
        XCTAssertEqual(track.song, "靠近一點點")
        XCTAssertEqual(track.singer, "梁心頤")
        XCTAssertEqual(track.sourceId, "0043mCuA40bdtr")
        XCTAssertEqual(track.playbackSelectionID, "tmp--tencent--0043mCuA40bdtr")
        XCTAssertTrue(track.canPlay)
    }

    func testFmEphemeralSelectedIDPercentEncodesTheSourceID() {
        XCTAssertEqual(
            FmPoolTrack.ephemeralSelectedID(platform: "kugou", sourceID: "a b/c"),
            "tmp--kugou--a%20b%2Fc")
    }

    func testFmShuffleIsAPermutationWithNoRepeatsAndExcludesIDs() {
        let pool = (0..<50).map {
            Track(id: "fm\($0)", platform: "tencent", song: "S\($0)", singer: "A",
                  sourceId: "src\($0)", selectedId: "tmp--tencent--src\($0)")
        }
        let shuffled = FmQueue.shuffledPool(pool, excluding: ["fm3", "fm7"])
        XCTAssertEqual(shuffled.count, 48)
        XCTAssertEqual(Set(shuffled.map(\.id)), Set(pool.map(\.id)).subtracting(["fm3", "fm7"]))
    }

    func testFmRebuildAvoidsImmediateRepeatOfLastTrack() {
        let pool = (0..<20).map {
            Track(id: "fm\($0)", platform: "tencent", song: "S\($0)", singer: "A",
                  sourceId: "src\($0)", selectedId: "tmp--tencent--src\($0)")
        }
        for _ in 0..<30 {
            let rebuilt = FmQueue.shuffledPool(pool, avoidingFirstID: "fm5")
            XCTAssertNotEqual(rebuilt.first?.id, "fm5")
            XCTAssertEqual(rebuilt.count, 20)
        }
    }

    func testFmDiscAngleMatchesMakeRotationSign() {
        // 暂停冻结取角必须与 CATransform3DMakeRotation 同号：旧 atan2(m21, m11)
        // 得到反向角（+60° 变 -60° 跳变）。
        for angle in [0.0, 0.5, 1.047, -0.7, 2.5, -2.9] {
            let transform = CATransform3DMakeRotation(CGFloat(angle), 0, 0, 1)
            XCTAssertEqual(FmDiscAngle.angle(from: transform), angle, accuracy: 0.0001)
        }
    }

    func testFmWatchdogRearmsOnPlayOnlyAfterPauseBeforeFirstSound() {
        var state = FmSoundWatchdogState()
        let selectionA = UUID()
        let selectionB = UUID()
        state.arm(selectionA)
        XCTAssertTrue(state.isArmed(for: selectionA))
        // 安装播放器时内部 play()：同一次选曲已布防，不重置点播起算的期限。
        XCTAssertFalse(state.shouldRearmOnPlay(selection: selectionA, startedPlaying: false))
        // pause 取消布防；首次出声前恢复须重新布防（重新计时 5 秒）。
        state.cancel()
        XCTAssertTrue(state.shouldRearmOnPlay(selection: selectionA, startedPlaying: false))
        // 已出声过的歌曲暂停恢复不布防。
        state.arm(selectionA)
        XCTAssertFalse(state.shouldRearmOnPlay(selection: selectionA, startedPlaying: true))
        // 切到新歌：新 selection 独立布防，上一首状态不残留。
        state.arm(selectionB)
        XCTAssertTrue(state.isArmed(for: selectionB))
        XCTAssertFalse(state.isArmed(for: selectionA))
        state.consume(selectionB)
        XCTAssertFalse(state.isArmed(for: selectionB))
    }

    func testFmPoolErrorCodeParsesServerCode() {
        // 2026-12-13 真机事故：池子接口 503 fm_not_ready 时 App 必须能在日志里
        // 打出状态码和服务端 code，而不是只剩 URLError.badServerResponse。
        let body = Data(#"{"detail":"FM 池子还没导入","code":"fm_not_ready"}"#.utf8)
        XCTAssertEqual(MusicAPI.fmErrorCode(from: body), "fm_not_ready")
        XCTAssertNil(MusicAPI.fmErrorCode(from: Data("not json".utf8)))
        XCTAssertNil(MusicAPI.fmErrorCode(from: Data(#"{"detail":"x"}"#.utf8)))
    }

    func testFmPoolCacheRoundTripsTracksWithoutPlaybackURLs() throws {
        // 接口失败时先用上次成功的池子播：缓存只存曲目与源 ID（FmPoolTrack
        // 字段），绝不存播放地址（模型里没有 URL 字段，往返后仍不应出现）。
        let suiteName = "FmPoolCacheTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        XCTAssertNil(FmPoolCache.load(defaults: defaults))
        let original = try makePoolTrack()
        FmPoolCache.save([original], defaults: defaults)
        let loaded = try XCTUnwrap(FmPoolCache.load(defaults: defaults))
        XCTAssertEqual(loaded, [original])
    }

    func testFmPoolTrackDecodesWithNullOptionals() throws {
        // 服务端空字段可能为 null：可选字段缺失不应让整池解析失败。
        let json = #"{"spotify_id":"spx","title":"歌","artist":"歌手","album":null,"duration":null,"cover":null,"platform":"netease","source_id":"42","tier":null}"#
        let track = try JSONDecoder().decode(FmPoolTrack.self, from: Data(json.utf8))
        XCTAssertEqual(track.spotifyID, "spx")
        XCTAssertNil(track.album)
        XCTAssertNil(track.duration)
        XCTAssertNil(track.tier)
    }

    func testFmWatchdogDowngradesQualityOnceThenSkips() {
        // 真机事故（build17）：FM 首曲卡在「正在准备音频…」5 秒没出声。
        // 看门狗第一次超时先降一档质量重播同一曲，第二次才跳歌上报。
        var state = FmDowngradeState()
        XCTAssertEqual(state.timeoutAction(forTrackID: "t1"), .downgrade)
        XCTAssertEqual(state.timeoutAction(forTrackID: "t1"), .skip)
        XCTAssertEqual(state.timeoutAction(forTrackID: "t1"), .downgrade, "跳过后同曲在新一轮可再次降档")
        XCTAssertEqual(state.timeoutAction(forTrackID: "t2"), .downgrade, "换曲后重新计数")
        state.clear()
        XCTAssertEqual(state.timeoutAction(forTrackID: "t2"), .downgrade)
    }

    func testAudioSessionConfigureGateRunsOnce() {
        // AVAudioSession.setActive 在主线程同步调用曾把主线程堵死（Hang Risk）：
        // 会话只允许在启动时后台配置一次，播放路径不再碰它。
        var gate = AudioSessionGate()
        XCTAssertTrue(gate.beginConfigure())
        XCTAssertFalse(gate.beginConfigure())
        XCTAssertFalse(gate.beginConfigure())
    }

    func testQuotaExceededMapsToBusyMessageAndRetriesAsNetwork() {
        // 服务端额度耗尽时回 503 d1_quota_exceeded：界面显示实话
        // 「服务繁忙，稍后重试」，且按瞬时网络类错误可重试一次。
        let error = NSError(domain: "ApuMusicQuota", code: 503)
        XCTAssertEqual(PlaybackFailure.message(error), "服务繁忙，稍后重试。")
        XCTAssertTrue(PlaybackFailure.isNetwork(error))
    }

    func testFmCreatePlaybackUsesEightSecondTimeoutNotThirty() async throws {
        DelayedPlaybackStub.delay = 0
        DelayedPlaybackStub.requestCount = 0
        DelayedPlaybackStub.observedTimeoutInterval = 0
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DelayedPlaybackStub.self]
        let original = MusicAPI.playbackSession
        MusicAPI.playbackSession = URLSession(configuration: configuration)
        defer { MusicAPI.playbackSession = original }

        let response = try await MusicAPI.createPlayback(
            PlaybackRequest(platform: "tencent", query: "靠近一點點 梁心頤",
                            selectedId: "tmp--tencent--0043mCuA40bdtr", quality: "high"),
            timeoutInterval: 8)
        XCTAssertEqual(response.task.id, "slow1")
        XCTAssertEqual(DelayedPlaybackStub.observedTimeoutInterval, 8, accuracy: 0.001)
    }

    private func makeFmPool(_ n: Int) -> [Track] {
        (0..<n).map {
            Track(id: "fm\($0)", platform: "tencent", song: "S\($0)", singer: "A",
                  sourceId: "src\($0)", selectedId: "tmp--tencent--src\($0)")
        }
    }

    func testFmRecent100MovedToTailNotInFront786() {
        let pool = makeFmPool(886)
        let recent = (0..<100).map { "fm\($0)" }
        let shuffled = FmQueue.shuffledPool(pool, recentIDs: recent)
        XCTAssertEqual(shuffled.count, 886)
        XCTAssertEqual(Set(shuffled.map(\.id)), Set(pool.map(\.id)), "round has no repeats")
        XCTAssertTrue(shuffled.prefix(786).allSatisfy { !recent.contains($0.id) },
                      "recent 100 must not appear in the front 786")
        XCTAssertEqual(Set(shuffled.suffix(100).map(\.id)), Set(recent))
    }

    func testFmRecentBelow200PoolNotMoved() {
        // 池子 <200 不挪：若误挪，最近的 25 首永远不会出现在首位；不真挪时
        // 200 次抽样里必然出现（概率上约 (1/2)^200 量级）。
        let pool = makeFmPool(50)
        let recent = Set((0..<25).map { "fm\($0)" })
        var sawRecentFirst = false
        for _ in 0..<200 {
            let shuffled = FmQueue.shuffledPool(pool, recentIDs: Array(recent))
            XCTAssertEqual(Set(shuffled.map(\.id)), Set(pool.map(\.id)))
            if let first = shuffled.first, recent.contains(first.id) { sawRecentFirst = true; break }
        }
        XCTAssertTrue(sawRecentFirst)
    }

    func testFmRecentStoreFrontDedupedCapped100() {
        let defaults = UserDefaults(suiteName: "fmrecent-\(UUID().uuidString)")!
        FmRecentStore.record("a", defaults: defaults)
        FmRecentStore.record("b", defaults: defaults)
        FmRecentStore.record("a", defaults: defaults)
        XCTAssertEqual(FmRecentStore.load(defaults: defaults), ["a", "b"])
        for i in 0..<150 { FmRecentStore.record("id\(i)", defaults: defaults) }
        let loaded = FmRecentStore.load(defaults: defaults)
        XCTAssertEqual(loaded.count, 100)
        XCTAssertEqual(loaded.first, "id149")
        XCTAssertEqual(loaded.last, "id50")
    }
}
