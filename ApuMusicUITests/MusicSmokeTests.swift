import XCTest

final class MusicSmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments += ["-ui-testing", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["UITEST_MODE"] = "1"
        app.launchEnvironment["APU_API_BASE_URL"] = "http://127.0.0.1:18765/api/v1"
        app.launch()
    }

    func testHomeRecommendationsAndSearchResultsAndPlayback() {
        XCTAssertTrue(app.staticTexts["为你精选"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons.matching(identifier: "歌曲-Hello").firstMatch.waitForExistence(timeout: 15))
        screenshot("首页")

        app.buttons["搜索音乐"].tap()
        let searchField = app.descendants(matching: .any)["搜索输入框"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        searchField.typeText("hello")
        let firstHello = app.buttons.matching(identifier: "歌曲-Hello").element(boundBy: 0)
        XCTAssertTrue(firstHello.waitForExistence(timeout: 8))
        screenshot("搜索")

        firstHello.tap()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        let playPause = app.buttons["全屏播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        let elapsed = app.staticTexts["已播放时间"]
        let advancing = expectation(for: NSPredicate(format: "exists == true AND label != %@", "0:00"), evaluatedWith: elapsed)
        wait(for: [playing, advancing], timeout: 15)
        screenshot("全屏播放")

        // 起点落在 sheet 顶栏（拖动指示器下方）上，落在状态栏区域（0.02）手势不进 sheet。
        let swipeStart = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
        let swipeEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86))
        swipeStart.press(forDuration: 0.05, thenDragTo: swipeEnd)
        let playerSheet = app.buttons["收起播放器"]
        let dismissed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: playerSheet)
        wait(for: [dismissed], timeout: 8)
        let miniPlayer = app.buttons["打开迷你播放器"]
        XCTAssertTrue(miniPlayer.waitForExistence(timeout: 5))
        screenshot("迷你播放条")
        miniPlayer.tap()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 5))
        XCTAssertEqual(playPause.label, "暂停")
    }

    func testBuild11SearchEntryFocusBestArtistAndCancel() {
        XCTAssertTrue(app.staticTexts["为你精选"].waitForExistence(timeout: 15))
        app.buttons["搜索音乐"].tap()
        let field = app.descendants(matching: .any)["搜索输入框"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("Adele")
        XCTAssertTrue(app.buttons["最佳艺人结果"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons.matching(identifier: "歌曲-Hello").firstMatch.waitForExistence(timeout: 12))
        app.buttons["取消搜索"].tap()
        XCTAssertTrue(app.staticTexts["为你精选"].waitForExistence(timeout: 5))
    }

    func testBuild11LyricsControlsOmitTrackNavigation() {
        app.buttons.matching(identifier: "歌曲-Hello").firstMatch.tap()
        let lyrics = app.buttons["展开歌词"]
        XCTAssertTrue(lyrics.waitForExistence(timeout: 8))
        lyrics.tap()
        XCTAssertTrue(app.buttons["关闭歌词"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["上一首"].exists)
        XCTAssertFalse(app.buttons["下一首"].exists)
        XCTAssertTrue(app.buttons["歌词播放控制"].exists)
        XCTAssertTrue(app.sliders.firstMatch.exists)
    }

    func testBuild12TappingVisibleLyricCardActuallyOpensFullscreen() {
        app.buttons.matching(identifier: "歌曲-Hello").firstMatch.tap()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        let lyrics = app.buttons["展开歌词"]
        XCTAssertTrue(lyrics.waitForExistence(timeout: 8))
        XCTAssertTrue(lyrics.isHittable, "歌词卡存在但不是可点击的命中目标")

        lyrics.tap()

        XCTAssertTrue(app.buttons["关闭歌词"].waitForExistence(timeout: 4), "点击可见歌词卡后应显示全屏歌词的关闭按钮")
        XCTAssertTrue(app.otherElements["全屏歌词"].exists || app.staticTexts["全屏歌词"].exists)
    }

    func testFmTabOpensFullscreenPlaysPausesSwitchesAndShowsLyrics() {
        XCTAssertTrue(app.staticTexts["为你精选"].waitForExistence(timeout: 15))
        let fmTab = app.buttons["导航-FM"]
        XCTAssertTrue(fmTab.waitForExistence(timeout: 5))
        screenshot("FM入口")

        fmTab.tap()
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 5))
        let playPause = app.buttons["FM播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [playing], timeout: 10)
        screenshot("FM播放中")

        playPause.tap()
        let paused = expectation(for: NSPredicate(format: "label == %@", "播放"), evaluatedWith: playPause)
        wait(for: [paused], timeout: 5)
        screenshot("FM暂停中")

        playPause.tap()
        let resumed = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [resumed], timeout: 5)

        // 连续切 20 首：不卡死、始终有播放控制（页内下一首 = 锁屏下一首同一路径），
        // 且按歌名断言 21 首（初始 + 20 次切）全不重复（桩池 25 首一轮不重复）。
        let next = app.buttons["FM下一首"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        let songTitle = app.staticTexts["FM歌曲名"]
        XCTAssertTrue(songTitle.waitForExistence(timeout: 5))
        var seenTitles = [songTitle.label]
        for _ in 0..<20 {
            let previous = seenTitles.last ?? ""
            next.tap()
            let sounding = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
            wait(for: [sounding], timeout: 8)
            let changed = expectation(for: NSPredicate(format: "label != %@", previous), evaluatedWith: songTitle)
            wait(for: [changed], timeout: 5)
            seenTitles.append(songTitle.label)
        }
        XCTAssertEqual(seenTitles.count, 21)
        XCTAssertEqual(Set(seenTitles).count, seenTitles.count, "连切出现重复歌曲: \(seenTitles)")
        XCTAssertTrue(app.staticTexts["阿噗FM"].exists)

        let record = app.descendants(matching: .any)["FM唱片"]
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        XCTAssertTrue(app.descendants(matching: .any)["FM歌词"].waitForExistence(timeout: 5))
        screenshot("FM歌词视图")
    }

    func testLibraryImportedPlaylistDetails() {
        app.launchArguments += ["--uitesting-playlist"]
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["我的收藏"].waitForExistence(timeout: 5))
        app.buttons["我的收藏"].tap()
        XCTAssertTrue(app.staticTexts["Spotify 喜欢的歌曲"].waitForExistence(timeout: 12))
        screenshot("我的收藏")
        app.staticTexts["Spotify 喜欢的歌曲"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "播放全部")).firstMatch.waitForExistence(timeout: 8))
        screenshot("歌单详情")
    }

    private func screenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "ApuMusic-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
