import XCTest
@testable import ApuMusic

/// build30: 播放页 / FM 页横屏封面流（复用 CodaCoverFlowView）的纯逻辑回归。
final class LandscapeCoverFlowTests: XCTestCase {
    private func makeTrack(_ id: String, song: String = "Song") -> Track {
        Track(id: id, platform: "tencent", song: song, singer: "Singer")
    }

    func testQueueItemsKeepOrderAndSingleTrackStillShows() {
        let a = makeTrack("a", song: "A")
        let b = makeTrack("b", song: "B")
        let two = LandscapeCoverFlowSupport.queueItems([a, b])
        XCTAssertEqual(two.map(\.id), ["a", "b"])
        XCTAssertEqual(two.map(\.title), ["A", "B"])

        let single = LandscapeCoverFlowSupport.queueItems([a])
        XCTAssertEqual(single.map(\.id), ["a"])
        XCTAssertEqual(single.map(\.title), ["A"])
    }

    func testFocusIndexCentersCurrentTrackAndFallsBack() {
        XCTAssertEqual(LandscapeCoverFlowSupport.focusIndex(itemIDs: ["a", "b", "c"], focusID: "b"), 1)
        XCTAssertEqual(LandscapeCoverFlowSupport.focusIndex(itemIDs: ["a", "b", "c"], focusID: "c"), 2)
        XCTAssertEqual(LandscapeCoverFlowSupport.focusIndex(itemIDs: ["a", "b", "c"], focusID: "missing"), 0)
        XCTAssertEqual(LandscapeCoverFlowSupport.focusIndex(itemIDs: [], focusID: "a"), 0)
    }

    func testFmItemsPutPlayedLeftCurrentCenterNextRight() {
        let played = makeTrack("p1", song: "Played 1")
        let current = makeTrack("cur", song: "Current")
        let next = makeTrack("next", song: "Next")
        let built = LandscapeCoverFlowSupport.fmItems(played: [played, current], current: current, next: next)
        XCTAssertEqual(built.items.map(\.id), ["p1", "cur", "next"])
        XCTAssertEqual(built.focusID, "cur")
        XCTAssertEqual(LandscapeCoverFlowSupport.focusIndex(itemIDs: built.items.map(\.id), focusID: built.focusID), 1)
    }

    func testFmItemsOmitNextWhenMissingAndDeduplicateHistory() {
        let played = makeTrack("p1", song: "Played 1")
        let current = makeTrack("cur", song: "Current")
        let built = LandscapeCoverFlowSupport.fmItems(played: [played, current, played], current: current, next: nil)
        XCTAssertEqual(built.items.map(\.id), ["p1", "cur"])
        XCTAssertEqual(built.focusID, "cur")
    }

    func testCoverFlowAppearLogIncludesScreenItemsAndIndex() {
        XCTAssertEqual(
            LandscapeCoverFlowSupport.appearLog(screen: "player", items: 3, index: 1),
            "coverflow appear screen=player items=3 index=1"
        )
        XCTAssertEqual(
            LandscapeCoverFlowSupport.appearLog(screen: "fm", items: 2, index: 0),
            "coverflow appear screen=fm items=2 index=0"
        )
    }

    func testPlaybackQueueCanSelectAndInsertForFmHistoryReplay() {
        let a = makeTrack("a", song: "A")
        let b = makeTrack("b", song: "B")
        let c = makeTrack("c", song: "C")
        var queue = PlaybackQueue(tracks: [a, b], startingAt: b)
        XCTAssertEqual(queue.current?.id, "b")
        XCTAssertEqual(queue.select(index: 0)?.id, "a")
        XCTAssertEqual(queue.current?.id, "a")
        XCTAssertNil(queue.select(index: 9))
        queue.insert(c, at: 1)
        XCTAssertEqual(queue.tracks.map(\.id), ["a", "c", "b"])
    }
}
