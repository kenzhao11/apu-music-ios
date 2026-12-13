import XCTest
@testable import ApuMusic

/// 网站版 FM（fm.js）对齐 iOS：池子字段、ephemeral selected_id、洗牌不重复、
/// FM 解析短超时（8 秒，不沿用老问题 23 的 30 秒）。
final class ApuFmTests: XCTestCase {
    private var poolJSONTrack: FmPoolTrack {
        get throws {
            let json = #"{"spotify_id":"abc123","title":"靠近一點點","artist":"梁心頤","album":"惡作劇之吻","duration":213,"cover":"https://example.invalid/c.jpg","platform":"tencent","source_id":"0043mCuA40bdtr","tier":"A"}"#
            return try JSONDecoder().decode(FmPoolTrack.self, from: Data(json.utf8))
        }
    }

    func testFmPoolDecodesWebsiteTrackFields() throws {
        let track = try poolJSONTrack
        XCTAssertEqual(track.spotifyID, "abc123")
        XCTAssertEqual(track.title, "靠近一點點")
        XCTAssertEqual(track.artist, "梁心頤")
        XCTAssertEqual(track.platform, "tencent")
        XCTAssertEqual(track.sourceID, "0043mCuA40bdtr")
        XCTAssertEqual(track.duration, 213)
    }

    func testFmTrackConversionUsesEphemeralSelectedIDLikeTheWebsite() throws {
        let track = try poolJSONTrack.asTrack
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
}
