import XCTest
@testable import ApuMusic

final class Build11InteractionTests: XCTestCase {
    func testBestArtistRequiresMatchingNameAndUsesCatalogPortrait() throws {
        let data = Data(#"{"artists":[{"platform":"netease","id":"1","name":"周杰伦","cover":"https://p1.music.126.net/portrait.jpg"},{"platform":"netease","id":"2","name":"周杰伦翻唱"}]}"#.utf8)
        let artists = try JSONDecoder().decode(ArtistSearchResponse.self, from: data).artists
        XCTAssertEqual(Build11Policy.bestArtist(in: artists, query: " 周杰伦 ")?.id, "1")
        XCTAssertEqual(Build11Policy.bestArtist(in: artists, query: "周杰")?.id, "1")
        XCTAssertNotNil(Build11Policy.artistImageURL(artists[0].cover, pixels: 300))
        XCTAssertNotNil(Build11Policy.artistImageURL(artists[0].cover, pixels: 640))
        XCTAssertNil(Build11Policy.artistImageURL(nil, pixels: 640))
    }

    func testManualLyricsScrollWaitsThreeSecondsFromRelease() {
        var follow = LyricsFollowPolicy()
        follow.beginDragging()
        XCTAssertFalse(follow.canFollow(at: 100))
        follow.endDragging(at: 100)
        XCTAssertFalse(follow.canFollow(at: 102.99))
        XCTAssertTrue(follow.canFollow(at: 103))
        follow.beginDragging()
        XCTAssertFalse(follow.canFollow(at: 200))
        follow.endDragging(at: 200)
        XCTAssertFalse(follow.canFollow(at: 202))
    }

    func testArtistPopularRowsAreFiveThenAtMostTen() {
        XCTAssertEqual(Build11Policy.popularCount(total: 30, expanded: false), 5)
        XCTAssertEqual(Build11Policy.popularCount(total: 30, expanded: true), 10)
        XCTAssertEqual(Build11Policy.popularCount(total: 3, expanded: true), 3)
    }

    func testQishuiIsRecognizedForImportPlaceholder() {
        XCTAssertTrue(Build11Policy.isQishuiLink("https://example.test/qishui/playlist/123"))
        XCTAssertTrue(Build11Policy.isQishuiLink("https://www.douyin.com/share/playlist/123"))
        XCTAssertFalse(Build11Policy.isQishuiLink("https://music.163.com/playlist?id=123"))
        XCTAssertTrue(Build11Policy.isQishuiPlatform("qishui"))
        XCTAssertTrue(Build11Policy.isQishuiPlatform("汽水音乐"))
        XCTAssertFalse(Build11Policy.isQishuiPlatform("netease"))
    }

    func testSpotifyTruncationNoticeIsExplicitAndDoesNotClaimMatchedCount() {
        XCTAssertEqual(Build11Policy.importNotice(platform: "spotify", truncated: true, count: 50), "已导入前 50 首（成功导入 50 首；未匹配歌曲已跳过）。")
        XCTAssertEqual(Build11Policy.importNotice(platform: "spotify", truncated: true, count: 12), "已导入前 50 首（成功导入 12 首；未匹配歌曲已跳过）。")
        XCTAssertNil(Build11Policy.importNotice(platform: "spotify", truncated: false, count: 12))
    }
}
