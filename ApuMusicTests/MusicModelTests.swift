import XCTest
import UIKit
@testable import ApuMusic

final class MusicModelTests: XCTestCase {
    func testSearchAndImportedPlaylistTracksDecodeStringAndNumericIdentifiers() throws {
        let json = Data(#"[{"id":2138,"platform":"tencent","song":"Hello","singer":"Adele","source_id":"002Il7Ya1tZ6UZ","playable":true},{"id":"1","platform":"kugou","song":"First song","singer":"Artist","status":"matched"},{"id":"335","platform":"","song":"Unavailable","singer":"Artist","status":"missing"},{"id":"9","platform":"netease","song":"Nope","singer":"Artist","playable":false}]"#.utf8)

        let tracks = try JSONDecoder().decode([Track].self, from: json)

        XCTAssertEqual(tracks.map(\.id), ["2138", "1", "335", "9"])
        XCTAssertEqual(tracks[0].sourceId, "002Il7Ya1tZ6UZ")
        XCTAssertTrue(tracks[0].canPlay)
        // A missing import match is still attempted: the backend can resolve it
        // by row id, exactly like the website.
        XCTAssertTrue(tracks[2].canPlay)
        // Only an explicit backend refusal stops the app from asking.
        XCTAssertFalse(tracks[3].canPlay)
    }

    func testSignedArtworkURLsKeepSignatureAndCredentialQueryParametersUnchanged() throws {
        for key in ["x-amz-credential", "x-amz-security-token", "x-goog-credential", "x-goog-security-token"] {
            let raw = "https://p1.music.126.net/a.jpg?param=300y300&\(key)=encoded%2Bcredential"
            XCTAssertEqual(Track.artworkURL(raw, tier: "large")?.absoluteString, raw)
        }
    }

    func testPlaybackRequestUsesServerFieldNames() throws {
        let request = PlaybackRequest(platform: "tencent", query: "Hello", selectedId: "2138", quality: "standard")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(request)) as? [String: Any])

        XCTAssertEqual(json["selected_id"] as? String, "2138")
        XCTAssertEqual(json["include_cover"] as? Bool, false)
        XCTAssertEqual(json["quality"] as? String, "standard")
        XCTAssertTrue(json.keys.contains("streaming_mode"))
        XCTAssertNil(json["streaming_mode"] as? String)
    }

    func testPlaybackTargetPostsTheRowIDTheWebsitePosts() throws {
        let json = Data(#"{"id":2138,"platform":"tencent","song":"Hello","singer":"Adele","source_id":"002Il7Ya1tZ6UZ"}"#.utf8)
        let track = try JSONDecoder().decode(Track.self, from: json)

        let target = PlaybackTarget(track: track, quality: .high)

        // App.vue: selectedId = track.selected_id || track.source_id, and
        // utils/track.js sets selected_id to the row id the API returned.
        XCTAssertEqual(target.selectedId, "2138")
        XCTAssertEqual(target.query, "Hello")
        XCTAssertEqual(target.platform, "tencent")
        XCTAssertEqual(target.quality.rawValue, "high")
        XCTAssertNil(target.streamingMode)
    }

    func testPlaybackSelectionKeepsThePlatformTrackIDInsteadOfSourceID() throws {
        let json = Data(#"{"id":2138,"platform":"tencent","song":"Hello","singer":"Adele","source_id":"002Il7Ya1tZ6UZ"}"#.utf8)
        let track = try JSONDecoder().decode(Track.self, from: json)

        XCTAssertEqual(track.playbackSelectionID, "2138")
        XCTAssertEqual(track.sourceId, "002Il7Ya1tZ6UZ")
    }

    func testSearchResultsMergeSourcesButKeepDistinctSongsDistinct() throws {
        let tracks = [
            Track(id: "tencent--2138--high", platform: "tencent", song: "Hello", singer: "Adele",
                  duration: 295, sourceId: "provider-1", selectedId: "2138"),
            Track(id: "netease--3--high", platform: "netease", song: " hello ", singer: "ADELE",
                  duration: 296, sourceId: "provider-2", selectedId: "3"),
            Track(id: "kugou--7--high", platform: "kugou", song: "Hello", singer: "Adele",
                  duration: 333, selectedId: "7")
        ]

        let merged = TrackDeduplicator.merge(tracks)

        XCTAssertEqual(merged.count, 2)
        XCTAssertEqual(merged[0].metadataSources.count, 2)
        XCTAssertEqual(merged[0].metadataSources.map(\.platform), ["tencent", "netease"])
        // Metadata only: playback always posts the first matched row.
        XCTAssertEqual(merged[0].playbackSelectionID, "2138")
    }

    func testUnplayableTrackNeverGetsAFallbackPlaybackCandidate() throws {
        let data = Data(#"{"id":"unavailable","platform":"tencent","song":"Hello","singer":"Adele","playback_candidates":[],"playable":false}"#.utf8)
        let track = try JSONDecoder().decode(Track.self, from: data)

        XCTAssertFalse(track.canPlay)
        XCTAssertTrue(track.metadataSources.isEmpty)
    }

    func testPlaybackSelectionUsesSelectedIDWhenSearchRowsHavePlaybackMetadataIDs() throws {
        let json = Data(#"{"id":"tencent--2138--high","platform":"tencent","song":"Hello","singer":"Adele","selected_id":"2138","source_id":"002Il7Ya1tZ6UZ"}"#.utf8)
        let track = try JSONDecoder().decode(Track.self, from: json)

        XCTAssertEqual(track.playbackSelectionID, "2138")
        XCTAssertEqual(track.sourceId, "002Il7Ya1tZ6UZ")
    }

    func testCompletedPlaybackAudioURLsAllowBackendRedirectSources() throws {
        let json = Data(#"{"id":2138,"status":"completed","audio_url":"/api/v1/playbacks/2138/audio","alac_source_url":"/api/v1/playbacks/2138/audio/source","quality":"high","format":"flac"}"#.utf8)
        let task = try JSONDecoder().decode(PlaybackTask.self, from: json)

        XCTAssertEqual(task.nativeAudioURL(relativeTo: MusicAPI.base)?.path, "/api/v1/playbacks/2138/audio")
        XCTAssertEqual(task.nativeAudioURL(relativeTo: MusicAPI.base)?.query, "v=2138")
    }

    func testGrowingNativeFlacIsPlayableExactlyLikeTheWebsite() throws {
        let json = Data(#"{"id":"task-1","status":"streaming","audio_url":"/api/v1/playbacks/task-1/audio","quality":"lossless","format":"flac"}"#.utf8)
        let task = try JSONDecoder().decode(PlaybackTask.self, from: json)

        // waitForReady() treats a growing plain FLAC as decodable, so the app
        // may start on it too; a failing decoder falls back to the local
        // transcode path inside the same song (never another source).
        XCTAssertNotNil(task.nativeAudioURL(relativeTo: MusicAPI.base))
    }

    func testLosslessWithoutNativeProgressiveBytesWaitsForCompletedAudio() throws {
        let json = Data(#"{"id":"task-2","status":"streaming","audio_url":"/api/v1/playbacks/task-2/audio","quality":"lossless","format":"m4a"}"#.utf8)
        let task = try JSONDecoder().decode(PlaybackTask.self, from: json)

        XCTAssertNil(task.nativeAudioURL(relativeTo: MusicAPI.base))
    }

    func testPlaybackCreationResponseDecodesWrappedTaskAndALACSources() throws {
        let json = Data(#"{"playback":{"id":"task-1","status":"streaming","streaming_mode":"wasm_alac","streaming_url":"/api/v1/playbacks/task-1/audio/stream","audio_url":"/api/v1/playbacks/task-1/audio"}}"#.utf8)

        let response = try JSONDecoder().decode(PlaybackStatusResponse.self, from: json)

        XCTAssertEqual(response.task.id, "task-1")
        XCTAssertEqual(response.task.streamingMode, "wasm_alac")
        XCTAssertEqual(response.task.streamingURL, "/api/v1/playbacks/task-1/audio/stream")
    }

    func testPlaybackCreationEnvelopeDecodesTaskReturnedByCurrentAPI() throws {
        let json = Data(#"{"playback":{"id":"task-3","status":"processing","quality":"high"}}"#.utf8)

        let response = try JSONDecoder().decode(PlaybackStatusResponse.self, from: json)

        XCTAssertEqual(response.task.id, "task-3")
        XCTAssertEqual(response.task.status, "processing")
    }

    func testPlaybackStatusResponseAlsoDecodesTaskEnvelope() throws {
        let json = Data(#"{"task":{"id":"task-2","status":"completed","audio_url":"/api/v1/playbacks/task-2/audio","alac_source_url":"/api/v1/playbacks/task-2/audio/source"}}"#.utf8)

        let response = try JSONDecoder().decode(PlaybackStatusResponse.self, from: json)

        XCTAssertEqual(response.task.audioURL, "/api/v1/playbacks/task-2/audio")
        XCTAssertEqual(response.task.alacSourceURL, "/api/v1/playbacks/task-2/audio/source")
    }

    func testAPIEndpointPreservesQueryAndStaysUnderConfiguredBasePath() throws {
        XCTAssertEqual(
            try MusicAPI.endpoint("search?q=hello world").absoluteString,
            "https://kenmusic.kdns.fr/api/v1/search?q=hello%20world"
        )
        XCTAssertThrowsError(try MusicAPI.endpoint("/other-endpoint"))
    }

    func testImportedPlaylistItemEnvelopeDecodes() throws {
        let json = Data(#"{"id":"spotify-liked","name":"Spotify 喜欢的歌曲","cover":"","items":[{"id":"1","platform":"kugou","song":"Song","singer":"Artist","status":"matched"}]}"#.utf8)

        let playlist = try JSONDecoder().decode(PlaylistDetail.self, from: json)

        XCTAssertEqual(playlist.id, "spotify-liked")
        XCTAssertEqual(playlist.items.first?.song, "Song")
    }

    func testPlaylistQueueFollowsOrderAndRepeatsFromStart() {
        var queue = PlaybackQueue(tracks: [track("one"), track("two")], startingAt: track("one"))

        XCTAssertEqual(queue.advance()?.id, "two")
        XCTAssertNil(queue.advance())
        XCTAssertEqual(queue.advance(repeatsPlaylist: true)?.id, "one")
    }

    func testPlaylistQueueAllowsSelectingShuffleItemAndSkipsUnavailableTracks() {
        var unavailable = track("unavailable")
        unavailable.playable = false
        var queue = PlaybackQueue(tracks: [track("one"), unavailable, track("three")], startingAt: track("one"))

        XCTAssertEqual(queue.tracks.map(\.id), ["one", "three"])
        XCTAssertEqual(queue.advance(shuffledIndex: 1)?.id, "three")
    }

    func testQueueSkipsEightConsecutiveFailuresWithoutLosingPlayableTail() {
        let tracks = (0..<9).map { track("song-\($0)") }
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[0])
        var attempted = Set<String>()
        for expected in tracks.dropLast() {
            XCTAssertEqual(queue.current?.id, expected.id)
            attempted.insert(expected.id)
            queue.markUnavailable(expected)
            XCTAssertNotNil(queue.advanceAfterFailure(attemptedIDs: attempted))
        }
        XCTAssertEqual(queue.current?.id, tracks.last?.id)
        XCTAssertEqual(queue.tracks.count, tracks.count)
    }

    func testAllUnavailableQueueTerminatesWithoutWrappingOrReattempting() {
        let tracks = (0..<8).map { track("song-\($0)") }
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[0])
        var attempted = Set<String>()
        for expected in tracks {
            XCTAssertEqual(queue.current?.id, expected.id)
            attempted.insert(expected.id)
            queue.markUnavailable(expected)
            let next = queue.advanceAfterFailure(attemptedIDs: attempted)
            if expected.id == tracks.last?.id { XCTAssertNil(next) }
            else { XCTAssertNotNil(next) }
        }
        XCTAssertNil(queue.advanceAfterFailure(attemptedIDs: attempted))
        XCTAssertNil(queue.advanceAfterFailure(attemptedIDs: attempted))
    }

    func testSharedUnavailableIDsAreExcludedWhenRebuildingQueue() {
        let tracks = [track("one"), track("two"), track("three")]
        let queue = PlaybackQueue(tracks: tracks, startingAt: tracks[0], excluding: ["two"])
        XCTAssertEqual(queue.tracks.map(\.id), ["one", "three"])
        let rejected = PlaybackQueue(tracks: [tracks[1]], startingAt: tracks[1], excluding: ["two"])
        XCTAssertTrue(rejected.isEmpty)
        var unavailable = track("unavailable")
        unavailable.playable = false
        XCTAssertTrue(PlaybackQueue(tracks: [unavailable], startingAt: unavailable).isEmpty)
    }

    func testNormalAdvanceSkipsRuntimeUnavailableTracksWithoutShrinkingQueue() {
        let tracks = [track("one"), track("two"), track("three")]
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[0])
        queue.markUnavailable(tracks[1])
        XCTAssertEqual(queue.advance()?.id, "three")
        XCTAssertEqual(queue.index, 2)
        XCTAssertEqual(queue.tracks.count, 3)
        XCTAssertNil(queue.advance())
    }

    func testRepeatAdvanceSkipsUnavailableHeadAndStopsWhenAllUnavailable() {
        let tracks = [track("one"), track("two"), track("three")]
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[2])
        queue.markUnavailable(tracks[0])
        XCTAssertEqual(queue.advance(repeatsPlaylist: true)?.id, "two")
        queue.markUnavailable(tracks[1])
        XCTAssertEqual(queue.advance(repeatsPlaylist: true)?.id, "three")
        queue.markUnavailable(tracks[2])
        XCTAssertNil(queue.advance(repeatsPlaylist: true))
        XCTAssertEqual(queue.index, 2)
    }

    func testShuffleAdvanceSkipsUnavailableTargetAndIsBounded() {
        let tracks = [track("one"), track("two"), track("three")]
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[2])
        queue.markUnavailable(tracks[0])
        XCTAssertEqual(queue.advance(shuffledIndex: 0)?.id, "two")
        XCTAssertEqual(queue.index, 1)
        XCTAssertNil(queue.advance(shuffledIndex: 99))
        queue.markUnavailable(tracks[1])
        queue.markUnavailable(tracks[2])
        XCTAssertNil(queue.advance(shuffledIndex: 0))
    }

    func testPreviousSkipsRuntimeUnavailableAndKeepsArrayAndIndexAligned() {
        let tracks = [track("one"), track("two"), track("three")]
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[1])
        queue.markUnavailable(tracks[0])
        XCTAssertEqual(queue.retreat()?.id, "three")
        XCTAssertEqual(queue.index, 2)
        XCTAssertEqual(queue.tracks[queue.index].id, queue.current?.id)
        XCTAssertEqual(queue.retreat()?.id, "two")
        queue.markUnavailable(tracks[1])
        queue.markUnavailable(tracks[2])
        XCTAssertNil(queue.retreat())
    }

    func testPrefetchSelectionUsesSameUnavailableSkipWithoutMovingActualQueue() {
        let tracks = [track("one"), track("two"), track("three")]
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[0])
        queue.markUnavailable(tracks[1])
        var preview = queue
        XCTAssertEqual(preview.advance()?.id, "three")
        XCTAssertEqual(queue.current?.id, "one")
        XCTAssertEqual(queue.index, 0)
    }

    func testContinuationAfterUnavailableCurrentKeepsCursorBeforeNewTail() {
        let tracks = [track("one"), track("two"), track("three")]
        var queue = PlaybackQueue(tracks: [tracks[0]], startingAt: tracks[0])
        queue.markUnavailable(tracks[0])
        queue.append([tracks[0], tracks[1], tracks[2], tracks[2]], excluding: ["two"])
        XCTAssertEqual(queue.tracks.map(\.id), ["one", "three"])
        XCTAssertEqual(queue.index, 0)
        XCTAssertEqual(queue.advance()?.id, "three")
        XCTAssertNil(queue.advance())
    }

    func testTransientFailuresAdvanceWithoutPermanentlyDisablingTracks() {
        let tracks = [track("one"), track("two"), track("three")]
        var queue = PlaybackQueue(tracks: tracks, startingAt: tracks[0])
        XCTAssertEqual(queue.advanceAfterFailure(attemptedIDs: ["one", "two"])?.id, "three")
        XCTAssertNil(queue.advanceAfterFailure(attemptedIDs: Set(tracks.map(\.id))))
        XCTAssertTrue(queue.tracks.allSatisfy(\.canPlay))
    }

    @MainActor
    func testArtworkPreviewReusesActualCachedListPixelsAtEveryScale() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/medium.jpg"))
        let other = try XCTUnwrap(URL(string: "https://example.com/other.jpg"))
        let image = UIImage(systemName: "music.note")!
        for pixels in [84, 126, 116, 174, 300] {
            let cache = ArtworkCache()
            cache.storeImage(image, for: url, pixelSize: pixels)
            XCTAssertTrue(cache.cachedPreviewImage(for: url) === image)
            XCTAssertNil(cache.cachedImage(for: url, pixelSize: 640))
            XCTAssertNil(cache.cachedPreviewImage(for: other))
        }
    }

    func testPlaylistQueueCanReorderAndKeepsCurrentSongSelected() {
        var queue = PlaybackQueue(tracks: [track("one"), track("two"), track("three")], startingAt: track("two"))

        queue.move(from: IndexSet(integer: 1), to: 3)

        XCTAssertEqual(queue.tracks.map(\.id), ["one", "three", "two"])
        XCTAssertEqual(queue.current?.id, "two")
        XCTAssertEqual(queue.index, 2)
    }

    func testTimedLyricWordsDecodeMillisecondsAndFollowTimestamp() throws {
        let json = Data(#"{"available":true,"plain":"hello","words":[{"start":1000,"end":2000,"words":[[1000,1400,"Hel"],[1400,2000,"lo"]]}]}"#.utf8)
        let lyrics = try JSONDecoder().decode(Lyrics.self, from: json)

        XCTAssertEqual(lyrics.timedLines.first?.text, "Hello")
        XCTAssertEqual(try XCTUnwrap(lyrics.timedLines.first?.start), 1, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(lyrics.timedLines.first?.words.first?.end), 1.4, accuracy: 0.001)
        XCTAssertTrue(lyrics.available)
    }

    func testMummyTencentMillisecondWordsDecodeToSecondsAndFollowAtSixtyTwoAndSixtyFive() throws {
        // Captured upstream words shape, shortened to the first 3 real lines; all timestamps remain raw milliseconds.
        let base64 = "eyJhdmFpbGFibGUiOnRydWUsInBsYXRmb3JtIjoidGVuY2VudCIsInRyYWNrX2lkIjoiMDAzQVVOWUkzc2Jnb00iLCJ3b3JkcyI6W3sic3RhcnQiOjYxNTkwLCJlbmQiOjYzOTEwLCJ3b3JkcyI6W1s2MTU5MCw2MTgxMCwi5L2gIl0sWzYxODEwLDYyMDAwLCLor7QiXSxbNjIwMDAsNjIyNDAsIuimgSJdLFs2MjI0MCw2MjMyMCwi5oiRIl0sWzYyNDAwLDYyOTUwLCLmrbsiXSxbNjI5NTAsNjMxODAsIuS6hiJdLFs2MzE4MCw2MzM3MCwi6L+ZIl0sWzYzMzcwLDYzNTUwLCLpopciXSxbNjM1NTAsNjM5MTAsIuW/gyJdXX0seyJzdGFydCI6NjQ3ODAsImVuZCI6NjczNzAsIndvcmRzIjpbWzY0NzgwLDY1MDUwLCLmnIAiXSxbNjUwNTAsNjUyMzAsIuWlvSJdLFs2NTIzMCw2NTQ2MCwi5rC4Il0sWzY1NDYwLDY1NTYwLCLov5wiXSxbNjU2NjAsNjYyNzAsIuWtmCJdLFs2NjI3MCw2NjUwMCwi5pS+Il0sWzY2NTAwLDY2NjgwLCLlnKgiXSxbNjY2ODAsNjY5NjAsIuWfgyJdLFs2Njk2MCw2NzM3MCwi5Y+KIl1dfSx7InN0YXJ0Ijo2ODQ3MCwiZW5kIjo3MDg1MCwid29yZHMiOltbNjg0NzAsNjg2MjAsIuWDjyJdLFs2ODYyMCw2ODgxMCwi5pyoIl0sWzY4ODEwLDY4OTcwLCLkuYMiXSxbNjg5NzAsNjkwOTUsIuS8iiJdLFs2OTIyMCw2OTc5MCwi5L+dIl0sWzY5NzkwLDcwMDAwLCLmjIEiXSxbNzAwMDAsNzAyMDAsIuedgCJdLFs3MDIwMCw3MDQ0MCwi56WeIl0sWzcwNDQwLDcwODUwLCLnp5giXV19XX0="
        let json = try XCTUnwrap(Data(base64Encoded: base64))
        let lyrics = try JSONDecoder().decode(Lyrics.self, from: json)
        XCTAssertEqual(lyrics.timedLines[0].start, 61.59, accuracy: 0.001)
        XCTAssertEqual(lyrics.timedLines[0].words[0].start, 61.59, accuracy: 0.001)
        XCTAssertEqual(LyricTimeline.index(at: 62, in: lyrics.timedLines), 0)
        XCTAssertEqual(LyricTimeline.index(at: 65, in: lyrics.timedLines), 1)
    }

    func testLRCPlainTextProducesTimestampedScrollingLines() throws {
        let json = Data(#"{"available":true,"plain":"[00:10.200]First lyric\n[00:12.500]Second lyric"}"#.utf8)
        let lyrics = try JSONDecoder().decode(Lyrics.self, from: json)

        XCTAssertEqual(lyrics.timedLines.map(\.text), ["First lyric", "Second lyric"])
        XCTAssertEqual(lyrics.timedLines[0].start, 10.2, accuracy: 0.001)
        XCTAssertEqual(lyrics.timedLines[0].end, 12.48, accuracy: 0.001)
    }

    func testHeartWallLRCAtTwentyThreeSecondsSelectsLineAt2260() throws {
        let plain = """
        [00:00.30]一个人眺望碧海和蓝天
        [00:07.54]在心里面那抹灰就淡一些
        [00:15.00]海豚从眼前飞越
        [00:22.60]好时光都该被宝贝
        """
        let json = try JSONSerialization.data(withJSONObject: ["available": true, "plain": plain])
        let lyrics = try JSONDecoder().decode(Lyrics.self, from: json)
        XCTAssertEqual(lyrics.timedLines.count, 4)
        XCTAssertEqual(lyrics.timedLines[3].text, "好时光都该被宝贝")
        XCTAssertEqual(LyricTimeline.index(at: 23, in: lyrics.timedLines), 3)
    }

    func testSearchRankingPutsExactOriginalCreditAheadOfCovers() {
        let tracks = [
            Track(id: "1", platform: "netease", song: "心墙 Beat", singer: "翻唱歌手"),
            Track(id: "2", platform: "netease", song: "心墙", singer: "林俊杰"),
            Track(id: "3", platform: "tencent", song: "心墙", singer: "其他歌手"),
        ]
        XCTAssertEqual(SearchRanking.preferOriginal(tracks, query: "心墙", artist: "林俊杰").first?.id, "2")
    }

    func testArtistGroupListsNamesAndFiltersOnlyCreditedSongs() throws {
        let tracks = [
            Track(id: "1", platform: "tencent", song: "晴天", singer: "周杰伦"),
            Track(id: "2", platform: "netease", song: "屋顶", singer: "周杰伦/温岚"),
            Track(id: "3", platform: "kugou", song: "Hello", singer: "Adele"),
            Track(id: "4", platform: "tencent", song: "Stay", singer: "A feat. B"),
        ]

        let groups = SearchGrouping.groups(for: tracks, query: "周杰伦")

        // The result page offers an artist tab; the old "歌手" text tab is gone.
        XCTAssertTrue(groups.contains { $0.title == "音乐人" })
        XCTAssertFalse(groups.contains { $0.title == "歌手" })

        // Tapping an artist shows that artist's songs only.
        XCTAssertEqual(SearchGrouping.tracks(forArtist: "周杰伦", in: tracks).map(\.id), ["1", "2"])
        XCTAssertEqual(SearchGrouping.tracks(forArtist: "Adele", in: tracks).map(\.id), ["3"])
        // A "feat." credit names both artists.
        XCTAssertEqual(SearchGrouping.tracks(forArtist: "B", in: tracks).map(\.id), ["4"])
        XCTAssertTrue(SearchGrouping.tracks(forArtist: "不存在的歌手", in: tracks).isEmpty)
    }

    func testLyricTimelineKeepsTheLastStartedLineAcrossGaps() throws {
        let json = Data(#"{"available":true,"plain":"[00:10.000]A\n[00:14.000]B\n[00:20.000]C"}"#.utf8)
        let lines = try JSONDecoder().decode(Lyrics.self, from: json).timedLines

        XCTAssertEqual(LyricTimeline.index(at: 0, in: lines), 0)
        XCTAssertEqual(LyricTimeline.index(at: 9.99, in: lines), 0)
        XCTAssertEqual(LyricTimeline.index(at: 10, in: lines), 0)
        // The old range test returned nil inside the 2 ms gap between lines.
        XCTAssertEqual(LyricTimeline.index(at: 13.99, in: lines), 0)
        XCTAssertEqual(LyricTimeline.index(at: 14, in: lines), 1)
        XCTAssertEqual(LyricTimeline.index(at: 99, in: lines), 2)
        XCTAssertEqual(LyricTimeline.index(at: 42, in: []), 0)
    }

    func testPreviewAudioIsRejectedOnlyWhenClearlyShorter() {
        XCTAssertTrue(AudioCompleteness.isClearlyShorter(actual: 30, expected: 240))
        XCTAssertTrue(AudioCompleteness.isClearlyShorter(actual: 200, expected: 240))
        // 85% or more is treated as the whole song, never as a preview.
        XCTAssertFalse(AudioCompleteness.isClearlyShorter(actual: 204, expected: 240))
        XCTAssertFalse(AudioCompleteness.isClearlyShorter(actual: 239, expected: 240))
        // Unknown lengths must never block a complete song.
        XCTAssertFalse(AudioCompleteness.isClearlyShorter(actual: 30, expected: nil))
        XCTAssertFalse(AudioCompleteness.isClearlyShorter(actual: nil, expected: 240))
        XCTAssertFalse(AudioCompleteness.isClearlyShorter(actual: 0, expected: 240))
    }

    func testDownloadProgressPublishesOnlyOnMeaningfulChange() {
        XCTAssertTrue(DownloadProgressGate.shouldPublish(previous: nil, next: 0, elapsed: 0))
        XCTAssertFalse(DownloadProgressGate.shouldPublish(previous: 0.10, next: 0.105, elapsed: 0.05))
        XCTAssertTrue(DownloadProgressGate.shouldPublish(previous: 0.10, next: 0.12, elapsed: 0.05))
        XCTAssertTrue(DownloadProgressGate.shouldPublish(previous: 0.10, next: 0.101, elapsed: 0.25))
        XCTAssertTrue(DownloadProgressGate.shouldPublish(previous: 0.98, next: 1.0, elapsed: 0.01))
        XCTAssertFalse(DownloadProgressGate.shouldPublish(previous: 0.5, next: 0.4, elapsed: 1))
    }

    func testArtistSearchDecodesStringAndNumericIdentifiers() throws {
        let json = Data(#"{"artists":[{"platform":"netease","id":6452,"name":"周杰伦","cover":"https://p1/x.jpg","album_count":27,"song_count":400},{"platform":"netease","id":"9","name":"A"}]}"#.utf8)

        let artists = try JSONDecoder().decode(ArtistSearchResponse.self, from: json).artists

        XCTAssertEqual(artists.map(\.id), ["6452", "9"])
        XCTAssertEqual(artists[0].name, "周杰伦")
        XCTAssertEqual(artists[0].albumCount, 27)
        XCTAssertEqual(artists[0].songCount, 400)
    }

    func testArtistDetailDecodesTopSongsAsPlayableTracks() throws {
        let json = Data(#"{"platform":"netease","id":"6452","name":"周杰伦","cover":"","tracks":[{"platform":"netease","id":"210049","song":"晴天","singer":"周杰伦","album":"叶惠美","duration":269,"cover":""}]}"#.utf8)

        let detail = try JSONDecoder().decode(ArtistDetail.self, from: json)

        XCTAssertEqual(detail.name, "周杰伦")
        XCTAssertEqual(detail.tracks.first?.song, "晴天")
        XCTAssertEqual(detail.tracks.first?.duration, 269)
        XCTAssertTrue(detail.tracks.first?.canPlay == true)
    }

    func testIncompleteArtistHotListKeepsTracksAndDoesNotClaimExhaustion() throws {
        let json = Data(#"{"platform":"netease","id":"6452","name":"周杰伦","tracks":[{"platform":"netease","id":"210049","song":"晴天","singer":"周杰伦","duration":269}],"incomplete":true,"warnings":["secondary provider unavailable"]}"#.utf8)
        let detail = try JSONDecoder().decode(ArtistDetail.self, from: json)
        XCTAssertEqual(detail.tracks.count, 1)
        XCTAssertEqual(detail.incomplete, true)
        XCTAssertEqual(detail.warnings, ["secondary provider unavailable"])
        XCTAssertTrue(detail.needsHotListRetry)
        XCTAssertEqual(detail.hotListNotice, "部分热门歌曲暂未加载，已显示 1 首，可重试。")
    }

    func testLegacyArtistHotListWithoutStatusRemainsDecodable() throws {
        let json = Data(#"{"platform":"netease","id":"6452","name":"周杰伦","tracks":[]}"#.utf8)
        let detail = try JSONDecoder().decode(ArtistDetail.self, from: json)
        XCTAssertNil(detail.incomplete)
        XCTAssertNil(detail.warnings)
        XCTAssertFalse(detail.needsHotListRetry)
        XCTAssertEqual(detail.hotListNotice, "没有找到符合条件的原版热门歌曲")
    }

    func testArtistWarningsAlsoAllowRetryAndCompleteShortfallIsExplicit() throws {
        let json = Data(#"{"platform":"netease","id":"6452","name":"周杰伦","tracks":[],"incomplete":false,"warnings":["provider unavailable"]}"#.utf8)
        var detail = try JSONDecoder().decode(ArtistDetail.self, from: json)
        XCTAssertTrue(detail.needsHotListRetry)
        XCTAssertEqual(detail.hotListNotice, "部分热门歌曲暂未加载，已显示 0 首，可重试。")
        detail.warnings = []
        XCTAssertFalse(detail.needsHotListRetry)
        XCTAssertEqual(detail.hotListNotice, "没有找到符合条件的原版热门歌曲")
    }

    func testImportResolveDecodesCollectionAndItsRows() throws {
        let json = Data(#"{"platform":"spotify","id":"abc","title":"我的歌单","cover":"https://i.scdn.co/x.jpg","source_url":"https://open.spotify.com/playlist/abc","items":[{"platform":"spotify","id":"t1","song":"和你在一起","singer":"李志","album":"","duration":216,"cover":""},{"id":2138,"song":"亂舞春秋","singer":"周杰倫","duration":240}],"truncated":true,"note":"公开页面最多列出前 50 首"}"#.utf8)

        let collection = try JSONDecoder().decode(ImportedCollection.self, from: json)

        XCTAssertEqual(collection.title, "我的歌单")
        XCTAssertEqual(collection.items.count, 2)
        XCTAssertEqual(collection.items[0].duration, 216)
        // Numeric ids decode to the same string the playback call posts.
        XCTAssertEqual(collection.items[1].id, "2138")
        XCTAssertTrue(collection.truncated == true)
    }

    func testImportMatchUsesOnlyTheFirstCandidateAndSkipsMissingRows() throws {
        let json = Data(#"{"items":[{"platform":"spotify","id":"t1","song":"和你在一起","singer":"李志","album":"","duration":216,"status":"matched","candidates":[{"platform":"netease","id":123,"song":"和你在一起","singer":"李志","duration":216,"cover":"https://p1/x.jpg"},{"platform":"joox","id":"j1","song":"和你在一起","singer":"李志","duration":216,"cover":""}]},{"platform":"spotify","id":"t2","song":"亂舞春秋","singer":"周杰倫","duration":240,"status":"missing","candidates":[]},{"platform":"spotify","id":"t1b","song":"和你在一起","singer":"李志","duration":216,"status":"matched","candidates":[{"platform":"netease","id":"123","song":"和你在一起","singer":"李志","duration":216,"cover":""}]}],"matches":{"matched":2,"total":3}}"#.utf8)

        let response = try JSONDecoder().decode(ImportMatchResponse.self, from: json)
        let built = PlaylistImporter.tracks(from: response.items, fallbackCover: nil)

        // One playable track: the missing row is skipped, the repeated song is
        // not added twice, and joox (the last source) is never preferred.
        XCTAssertEqual(built.tracks.count, 1)
        XCTAssertEqual(built.skipped, 1)
        let track = try XCTUnwrap(built.tracks.first)
        XCTAssertEqual(track.platform, "netease")
        XCTAssertEqual(track.id, "123")
        XCTAssertEqual(track.selectedId, "123")
        XCTAssertEqual(track.sourceId, "123")
        XCTAssertEqual(track.song, "和你在一起")
        XCTAssertEqual(track.singer, "李志")
        XCTAssertEqual(track.duration, 216)
        XCTAssertEqual(track.cover, "https://p1/x.jpg")
        XCTAssertTrue(track.canPlay)
    }

    func testImportRetainsMissingRowsAsGreyPlaceholdersInsteadOfDroppingThem() throws {
        let json = Data(#"{"items":[{"platform":"spotify","id":"t1","song":"女儿殿下","singer":"Jay Chou","duration":224,"status":"matched","candidates":[{"platform":"netease","id":"n1","song":"女儿殿下","singer":"周杰伦","duration":224,"cover":""}]},{"platform":"spotify","id":"t2","song":"某首无音源","singer":"某歌手","duration":200,"status":"missing","reason":"没收录","candidates":[]}],"matches":{"matched":1,"total":2}}"#.utf8)

        let response = try JSONDecoder().decode(ImportMatchResponse.self, from: json)
        let built = PlaylistImporter.playlistTracks(from: response.items, fallbackCover: nil)

        // Partial import: the matched row plays, the missing row stays in
        // the playlist greyed out (playable == false, canPlay == false) so
        // it can be re-matched later instead of vanishing silently.
        XCTAssertEqual(built.tracks.count, 2)
        XCTAssertEqual(built.matched, 1)
        XCTAssertEqual(built.missing, 1)
        XCTAssertTrue(built.tracks[0].canPlay)
        let placeholder = built.tracks[1]
        XCTAssertEqual(placeholder.song, "某首无音源")
        XCTAssertEqual(placeholder.singer, "某歌手")
        XCTAssertEqual(placeholder.sourceId, "t2")
        XCTAssertEqual(placeholder.playable, false)
        XCTAssertEqual(placeholder.status, "missing")
        XCTAssertFalse(placeholder.canPlay)
    }

    func testApplyRematchReplacesOnlyPlaceholdersThatNowMatch() throws {
        let placeholder = Track(id: "import-missing-t2", platform: "spotify", song: "某首无音源", singer: "某歌手", duration: 200, sourceId: "t2", playable: false, status: "missing")
        let playable = Track(id: "n1", platform: "netease", song: "女儿殿下", singer: "周杰伦", duration: 224, sourceId: "n1", playable: true, status: "matched")
        let rows = [
            MatchedImportItem(platform: "spotify", id: "t2", song: "某首无音源", singer: "某歌手", duration: 200, status: "missing", candidates: []),
        ]
        let stillMissing = PlaylistImporter.applyRematch(to: [playable, placeholder], rows: rows, fallbackCover: nil)
        XCTAssertEqual(stillMissing, [playable, placeholder])

        let matchedRows = [
            MatchedImportItem(platform: "spotify", id: "t2", song: "某首无音源", singer: "某歌手", duration: 200, status: "matched", candidates: [ImportedCandidate(platform: "tencent", id: "q9", song: "某首无音源", singer: "某歌手", duration: 201, cover: "")]),
        ]
        let rematched = PlaylistImporter.applyRematch(to: [playable, placeholder], rows: matchedRows, fallbackCover: nil)
        XCTAssertEqual(rematched.count, 2)
        XCTAssertEqual(rematched[0], playable)
        XCTAssertTrue(rematched[1].canPlay)
        XCTAssertEqual(rematched[1].platform, "tencent")
        XCTAssertEqual(rematched[1].id, "q9")
        XCTAssertNil(rematched[1].playable)
    }

    /// Production incident: one /collections/match request for a whole
    /// playlist burned the Worker's per-request subrequest budget
    /// within ~3 songs and the rest came back as false "not found".
    /// Matching must go in small batches and retry deferred rows until
    /// every row has a definite answer.
    func testImportMatchAllBatchesAndRetriesDeferredRows() async throws {
        let items = (1...9).map { ImportedItem(platform: "spotify", id: "t\($0)", song: "歌\($0)", singer: "歌手", duration: 200) }
        var batchSizes: [Int] = []
        var attempts: [String: Int] = [:]
        var progress: [(Int, Int)] = []
        let rows = try await PlaylistImporter.matchAll(items: items, onProgress: { progress.append(($0, $1)) }) { batch in
            batchSizes.append(batch.count)
            return batch.map { item in
                let attempt = (attempts[item.id] ?? 0) + 1
                attempts[item.id] = attempt
                // First round only the first 3 distinct songs resolve;
                // everything else is deferred (budget spent), then the
                // retry round resolves them.
                let resolved = attempt > 1 || Int(item.id.dropFirst())! <= 3
                return MatchedImportItem(
                    platform: "spotify", id: item.id, song: item.song, singer: item.singer,
                    duration: item.duration,
                    status: resolved ? "matched" : "deferred",
                    candidates: resolved ? [ImportedCandidate(platform: "netease", id: "n" + item.id, song: item.song, singer: item.singer, duration: item.duration, cover: "")] : [])
            }
        }
        XCTAssertTrue(batchSizes.allSatisfy { $0 <= PlaylistImporter.matchBatchSize }, "batch larger than limit: \(batchSizes)")
        XCTAssertEqual(rows.count, 9)
        XCTAssertEqual(rows.map { $0.id }, items.map { $0.id })
        XCTAssertTrue(rows.allSatisfy { $0.status == "matched" })
        XCTAssertEqual(progress.last?.0, 9)
        XCTAssertEqual(progress.last?.1, 9)
    }

    func testImportMatchAllStopsWhenRowsStayDeferred() async throws {
        let items = (1...3).map { ImportedItem(platform: "spotify", id: "t\($0)", song: "歌\($0)", singer: "歌手", duration: 200) }
        var fetchCalls = 0
        let rows = try await PlaylistImporter.matchAll(items: items) { batch in
            fetchCalls += 1
            return batch.map { MatchedImportItem(platform: "spotify", id: $0.id, song: $0.song, singer: $0.singer, duration: $0.duration, status: "deferred", candidates: []) }
        }
        XCTAssertEqual(rows.count, 3)
        XCTAssertTrue(rows.allSatisfy { $0.status == "deferred" })
        XCTAssertLessThan(fetchCalls, 20)
    }

    /// The reviewer's build10 finding: `add` replaced an existing file for every
    /// caller. Only the explicit “重新下载” may do that; a first download, a
    /// background completion and the repair pass must leave a healthy file alone.
    func testDownloadStoreReplacesOnlyWhenExplicitlyAllowed() throws {
        let track = Track(id: "test-download-guard", platform: "tencent", song: "Guard", singer: "T")
        let dir = FileManager.default.temporaryDirectory
        let first = dir.appendingPathComponent("guard-first.mp3")
        let second = dir.appendingPathComponent("guard-second.mp3")
        try Data([0x49, 0x44, 0x33, 0x04]).write(to: first)
        try Data([0x49, 0x44, 0x33, 0x05]).write(to: second)
        defer {
            if let item = DownloadStore.tracks.first(where: { $0.track.id == track.id }) {
                DownloadStore.remove(item)
            }
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }

        try DownloadStore.add(track, file: first)
        let saved = try XCTUnwrap(DownloadStore.localURL(for: track))
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))

        // A second landing without permission is refused and the old file stays.
        XCTAssertThrowsError(try DownloadStore.add(track, file: second))
        XCTAssertEqual(DownloadStore.localURL(for: track), saved)
        XCTAssertTrue(FileManager.default.fileExists(atPath: saved.path))

        // The explicit re-download path may replace the verified new file.
        try DownloadStore.add(track, file: second, replaceExisting: true)
        let replaced = try XCTUnwrap(DownloadStore.localURL(for: track))
        XCTAssertNotEqual(replaced, saved)
        XCTAssertFalse(FileManager.default.fileExists(atPath: saved.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: replaced.path))
    }

    private func track(_ id: String) -> Track {
        Track(id: id, platform: "netease", song: id, singer: "Artist", playable: true)
    }
}
