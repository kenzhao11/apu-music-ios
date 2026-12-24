import UIKit
import XCTest

final class MusicSmokeTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        // 每个用例从竖屏开始，避免上一个横屏用例（teardown 异步恢复）让下一个
        // 用例在横屏里启动、搜索页键盘不出现（run 50487307841 的既有 flake）。
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments += ["-ui-testing", "-AppleLanguages", "(zh-Hans)", "-AppleLocale", "zh_CN"]
        app.launchEnvironment["UITEST_MODE"] = "1"
        app.launchEnvironment["APU_API_BASE_URL"] = "http://127.0.0.1:18765/api/v1"
        app.launch()
    }

    /// build21: 从搜索页打开 Hello 并等它进入播放（旧首页入口已移除，
    /// 播放相关断言保持不变，只是入场路径换成搜索标签）。
    private func openHelloFromSearch() {
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 15))
        let searchButton = app.buttons["搜索按钮"]
        XCTAssertTrue(searchButton.waitForExistence(timeout: 8))
        searchButton.tap()
        let searchField = app.descendants(matching: .any)["搜索输入框"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 8))
        // 先主动点一下输入框建立焦点，再等键盘：仅依赖 focusOnOpen 在模拟器
        // 较慢/刚旋转回竖屏时会偶发不弹键盘。
        searchField.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("hello")
        let firstHello = app.buttons.matching(identifier: "歌曲-Hello").element(boundBy: 0)
        XCTAssertTrue(firstHello.waitForExistence(timeout: 8))
        firstHello.tap()
    }

    /// Apple Music 改版：标签栏 首页/发现/资料库 + 独立搜索圆钮；冷启动默认首页并自动开播 FM。
    func testBuild21TabBarHasThreeTabsDefaultsToFmAndColdStartPlays() {
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 15))
        screenshot("apple-ui-首页")
        // 真机/模拟器曾整片黑底：NavigationStack 不透明背景盖住 MusicShell 的封面流动背景。
        // 首页左侧留白处应采到封面色彩，而不是纯黑。
        assertAmbientBackground(app.screenshot(), points: [(0.02, 0.44), (0.02, 0.52), (0.02, 0.30)], page: "首页")
        Thread.sleep(forTimeInterval: 2.2)
        screenshot("apple-ui-首页-2s")
        XCTAssertTrue(app.buttons["导航-首页"].exists)
        XCTAssertTrue(app.buttons["导航-阿噗FM"].exists)
        XCTAssertTrue(app.buttons["导航-发现"].exists)
        XCTAssertTrue(app.buttons["导航-资料库"].exists)
        let homeTab = app.buttons["导航-首页"]
        let fmTab = app.buttons["导航-阿噗FM"]
        let discoverTab = app.buttons["导航-发现"]
        let libraryTab = app.buttons["导航-资料库"]
        XCTAssertLessThan(homeTab.frame.minX, fmTab.frame.minX, "Dock 顺序应为 首页、阿噗FM、发现、资料库")
        XCTAssertLessThan(fmTab.frame.minX, discoverTab.frame.minX)
        XCTAssertLessThan(discoverTab.frame.minX, libraryTab.frame.minX)
        XCTAssertFalse(app.buttons["导航-FM"].exists, "Dock 入口应叫 导航-阿噗FM")
        XCTAssertFalse(app.buttons["导航-搜索"].exists, "搜索不再是 Dock 圆钮")
        let search = app.buttons["搜索按钮"]
        XCTAssertTrue(search.exists, "搜索应放在右上角")
        XCTAssertTrue(search.isHittable, "右上角搜索按钮应可点")
        let fmCard = app.buttons["首页FM卡"]
        XCTAssertTrue(fmCard.waitForExistence(timeout: 8))
        fmCard.tap()
        // 冷启动自动开播 FM 时 fullScreenCover 可能吞掉第一次点击（run 51581269471 偶发），重试一次。
        if !app.staticTexts["阿噗FM"].waitForExistence(timeout: 4) {
            XCTAssertTrue(fmCard.waitForExistence(timeout: 4))
            fmCard.tap()
        }
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 12))
        let playPause = app.buttons["FM播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [playing], timeout: 15)
        screenshot("FM入口")

        // build36: 阿噗FM 进入后必须能回首页：Dock 点首页 + 下滑手势 + 左边缘右滑。
        XCTAssertTrue(homeTab.waitForExistence(timeout: 5))
        homeTab.tap()
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 8), "点 Dock 首页应返回首页")
        XCTAssertTrue(fmCard.waitForExistence(timeout: 8))
        fmCard.tap()
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 12))
        let pullDown = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.28))
        pullDown.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86)))
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 8), "阿噗FM 下滑手势应返回首页")
        XCTAssertTrue(fmCard.waitForExistence(timeout: 8))
        fmCard.tap()
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 12))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)))
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 8), "阿噗FM 左边缘右滑应返回首页")
    }

    func testHomeRecommendationsAndSearchResultsAndPlayback() {
        // build21 入场改版：冷启动默认 FM，先切搜索标签再走原搜索→播放断言。
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 15))
        app.buttons["搜索按钮"].tap()
        let searchField = app.descendants(matching: .any)["搜索输入框"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        searchField.typeText("hello")
        let firstHello = app.buttons.matching(identifier: "歌曲-Hello").element(boundBy: 0)
        XCTAssertTrue(firstHello.waitForExistence(timeout: 8))
        screenshot("搜索")

        firstHello.tap()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        // build37: 真机 iOS 26 上跨层级 matchedGeometryEffect 会让播放页海报消失/迷你条封面错位；
        // 搜索歌曲进入播放页后封面必须独立存在且为海报尺寸。
        let cover = app.descendants(matching: .any)["歌曲封面"]
        XCTAssertTrue(cover.waitForExistence(timeout: 8), "搜索歌曲播放页应显示封面")
        XCTAssertGreaterThan(cover.frame.width, 100, "播放页封面应有海报尺寸，实际 \(cover.frame)")
        let playPause = app.buttons["全屏播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        let elapsed = app.staticTexts["已播放时间"]
        let advancing = expectation(for: NSPredicate(format: "exists == true AND label != %@", "0:00"), evaluatedWith: elapsed)
        wait(for: [playing, advancing], timeout: 15)
        screenshot("全屏播放")
        screenshot("apple-ui-播放页")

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

    func testPlayerCoverOverlayTransitionRecordingAndPullDown() throws {
        openHelloFromSearch()
        let close = app.buttons["收起播放器"]
        XCTAssertTrue(close.waitForExistence(timeout: 20))
        close.tap()
        let mini = app.buttons["打开迷你播放器"]
        XCTAssertTrue(mini.waitForExistence(timeout: 20))
        func recorder(_ action: String) throws -> Int {
            let done = expectation(description: "recorder-\(action)")
            let url = URL(string: "http://127.0.0.1:18765/test-only/transition/\(action)")!
            var status = -1
            URLSession.shared.dataTask(with: url) { _, response, error in
                XCTAssertNil(error)
                status = (response as? HTTPURLResponse)?.statusCode ?? -1
                done.fulfill()
            }.resume()
            wait(for: [done], timeout: 20)
            return status
        }
        let startStatus = try recorder("start")
        XCTAssertEqual(startStatus, 200)
        Thread.sleep(forTimeInterval: 0.4)
        mini.tap()
        XCTAssertTrue(close.waitForExistence(timeout: 20))
        XCTAssertTrue(app.descendants(matching: .any)["播放器全屏叠层"].exists)
        // 转场证据：托管 macos-15 arm64 runner 的虚拟化 VideoToolbox 没有编码器，
        // simctl recordVideo 写出 0 字节（桩返回 503）。连续截图在任何环境都能采到
        // 封面飞入的逐帧画面，并可离线合成 2 秒转场视频。
        screenshot("apple-ui-封面飞入")
        for frame in 0..<12 {
            screenshot(String(format: "apple-ui-封面转场-%02d", frame))
            Thread.sleep(forTimeInterval: 0.15)
        }
        let stopStatus = try recorder("stop")
        // 200 = 录屏桩写出了非空视频；503 = 当前环境不能录 simctl 视频（仅证据缺省）。
        // 其它状态说明桩或录屏流程坏了，仍然判失败。
        XCTAssertTrue(stopStatus == 200 || stopStatus == 503, "unexpected recorder stop status \(stopStatus)")
        let start = close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)))
        let dismissed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: close)
        wait(for: [dismissed], timeout: 20)
        XCTAssertTrue(mini.exists)
    }

    func testBuild11SearchEntryFocusBestArtistAndCancel() {
        // build21: 首页已不在标签栏，搜索从搜索标签进入；取消回到默认 FM 标签。
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 15))
        app.buttons["搜索按钮"].tap()
        let field = app.descendants(matching: .any)["搜索输入框"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("Adele")
        XCTAssertTrue(app.buttons["最佳艺人结果"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons.matching(identifier: "歌曲-Hello").firstMatch.waitForExistence(timeout: 12))
        app.buttons["取消搜索"].tap()
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 5))
    }

    func testBuild11LyricsControlsOmitTrackNavigation() {
        openHelloFromSearch()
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
        openHelloFromSearch()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        let lyrics = app.buttons["展开歌词"]
        XCTAssertTrue(lyrics.waitForExistence(timeout: 8))
        XCTAssertTrue(lyrics.isHittable, "歌词卡存在但不是可点击的命中目标")

        lyrics.tap()

        XCTAssertTrue(app.buttons["关闭歌词"].waitForExistence(timeout: 4), "点击可见歌词卡后应显示全屏歌词的关闭按钮")
        XCTAssertTrue(app.otherElements["全屏歌词"].exists || app.staticTexts["全屏歌词"].exists)
    }

    func testFmTabOpensFullscreenPlaysPausesSwitchesAndShowsLyrics() {
        // Apple Music 改版：FM 从首页大卡进入（不再是标签）。
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 15))
        let fmCard = app.buttons["首页FM卡"]
        XCTAssertTrue(fmCard.waitForExistence(timeout: 20))
        fmCard.tap()
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 20))
        let playPause = app.buttons["FM播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 20))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [playing], timeout: 20)
        screenshot("FM播放中")
        screenshot("apple-ui-FM")
        Thread.sleep(forTimeInterval: 2.2)
        screenshot("apple-ui-FM-2s")

        playPause.tap()
        let paused = expectation(for: NSPredicate(format: "label == %@", "播放"), evaluatedWith: playPause)
        wait(for: [paused], timeout: 20)
        screenshot("FM暂停中")

        playPause.tap()
        let resumed = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [resumed], timeout: 20)

        // 连续切 20 首：不卡死、始终有播放控制（页内下一首 = 锁屏下一首同一路径），
        // 且按歌名断言 21 首（初始 + 20 次切）全不重复（桩池 25 首一轮不重复）。
        let next = app.buttons["FM下一首"]
        XCTAssertTrue(next.waitForExistence(timeout: 20))
        let songTitle = app.staticTexts["FM歌曲名"]
        XCTAssertTrue(songTitle.waitForExistence(timeout: 20))
        var seenTitles = [songTitle.label]
        for index in 0..<20 {
            let previous = seenTitles.last ?? ""
            if index == 0 { screenshot("apple-ui-切换前") }
            next.tap()
            // 先等歌名真的换掉，再确认新歌在播；慢 CI 上 UI 查询可能落后几秒。
            let changed = expectation(for: NSPredicate(format: "label != %@", previous), evaluatedWith: songTitle)
            wait(for: [changed], timeout: 20)
            let sounding = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
            wait(for: [sounding], timeout: 20)
            seenTitles.append(songTitle.label)
            if index == 0 {
                Thread.sleep(forTimeInterval: 2.0)
                screenshot("apple-ui-切换后")
            }
        }
        XCTAssertEqual(seenTitles.count, 21)
        XCTAssertEqual(Set(seenTitles).count, seenTitles.count, "连切出现重复歌曲: \(seenTitles)")
        XCTAssertTrue(app.staticTexts["阿噗FM"].exists)

        let record = app.descendants(matching: .any)["FM唱片"]
        XCTAssertTrue(record.waitForExistence(timeout: 20))
        record.tap()
        XCTAssertTrue(app.descendants(matching: .any)["FM歌词"].waitForExistence(timeout: 20))
        screenshot("FM歌词视图")
    }

    /// build30: 发现页 + 本周黑胶卡片 + 周唱片详情；截图验收且关键文字不被截断/不与播放键重叠。
    func testBuild30DiscoverPageAndWeeklyDetail() {
        XCTAssertTrue(app.staticTexts["首页"].waitForExistence(timeout: 15))
        let fmCard = app.buttons["首页FM卡"]
        XCTAssertTrue(fmCard.waitForExistence(timeout: 8))
        fmCard.tap()
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 8))
        let discoverButton = app.buttons["FM发现按钮"]
        XCTAssertTrue(discoverButton.waitForExistence(timeout: 10))
        XCTAssertTrue(discoverButton.isHittable)
        discoverButton.tap()

        XCTAssertTrue(app.staticTexts["发现标题"].waitForExistence(timeout: 5))
        for scene in ["全部", "深夜", "写代码", "通勤"] {
            let tile = app.buttons["场景-\(scene)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 5), "缺少场景频道 \(scene)")
            XCTAssertTrue(tile.isHittable)
        }
        XCTAssertTrue(app.buttons["语种-不限"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["场景频道"].exists)
        XCTAssertTrue(app.staticTexts["本周黑胶"].exists)

        let card = app.buttons["本周唱片卡片"]
        XCTAssertTrue(card.waitForExistence(timeout: 8))
        XCTAssertTrue(card.label.contains("深夜·伤感的国语"), "卡片标题缺失/被截断: \(card.label)")
        XCTAssertTrue(card.label.contains("30 首"), "卡片歌曲数缺失: \(card.label)")
        XCTAssertTrue(card.label.contains("已听 5/30"), "已听应优先用 heard_count=5 而非 progress_index=25: \(card.label)")
        XCTAssertFalse(card.label.contains("已听 25/30"))
        XCTAssertTrue(card.label.contains("唱片 · 12月14日–20日"), "日期范围缺失: \(card.label)")

        let play = app.buttons["本周唱片播放"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        XCTAssertTrue(play.isHittable)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(card.frame.minX >= 0 && card.frame.maxX <= window.maxX + 1, "卡片溢出屏幕: \(card.frame) window=\(window)")
        XCTAssertTrue(play.frame.minX >= card.frame.minX && play.frame.maxX <= card.frame.maxX + 1,
                      "播放键溢出卡片: \(play.frame) card=\(card.frame)")
        XCTAssertTrue(app.staticTexts["往期唱片会放在这里"].waitForExistence(timeout: 5))
        screenshot("build30发现页")
        screenshot("apple-ui-发现")

        card.tap()
        let detailTitle = app.staticTexts["周唱片详情标题"]
        XCTAssertTrue(detailTitle.waitForExistence(timeout: 5))
        XCTAssertEqual(detailTitle.label, "深夜·伤感的国语")
        XCTAssertTrue(detailTitle.frame.minX >= 0 && detailTitle.frame.maxX <= window.maxX + 1,
                      "详情标题溢出屏幕: \(detailTitle.frame)")
        let detailInfo = app.staticTexts["周唱片详情信息"]
        XCTAssertTrue(detailInfo.waitForExistence(timeout: 5))
        XCTAssertTrue(detailInfo.label.contains("共 30 首"))
        XCTAssertTrue(detailInfo.label.contains("伤感"))
        let listened = app.staticTexts["周唱片已听"]
        XCTAssertTrue(listened.waitForExistence(timeout: 5))
        XCTAssertEqual(listened.label, "已听 5/30")
        XCTAssertTrue(app.buttons["周唱片歌曲-1"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["周唱片歌曲-30"].exists || app.buttons["周唱片歌曲-8"].exists)
        screenshot("build30周唱片详情")

        // 返回发现页，再返回 FM 页（当前 tab 布局不变）。
        app.buttons["周唱片返回"].tap()
        XCTAssertTrue(app.staticTexts["发现标题"].waitForExistence(timeout: 5))
        app.buttons["发现返回"].tap()
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["导航-阿噗FM"].waitForExistence(timeout: 5), "阿噗FM 应是 Dock 标签")
    }

    func testLibraryImportedPlaylistDetails() {
        app.launchArguments += ["--uitesting-playlist"]
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["导航-资料库"].waitForExistence(timeout: 5))
        app.buttons["导航-资料库"].tap()
        let importedTitleText = app.staticTexts["Spotify 喜欢的歌曲"]
        let importedTitleButton = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Spotify 喜欢的歌曲")).firstMatch
        let importedTitle = importedTitleText.waitForExistence(timeout: 12) ? importedTitleText : importedTitleButton
        XCTAssertTrue(importedTitle.waitForExistence(timeout: 4), "资料库应显示最近添加的 Spotify 喜欢的歌曲")
        screenshot("我的收藏")
        screenshot("apple-ui-资料库")
        // 资料库/已下载列表在 iOS 26 真机上曾被 List 不透明底色盖黑，这里断言背景是封面流动色。
        assertAmbientBackground(app.screenshot(), points: [(0.02, 0.35), (0.98, 0.35), (0.02, 0.62)], page: "资料库")
        importedTitle.tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "播放全部")).firstMatch.waitForExistence(timeout: 8))
        screenshot("歌单详情")
        screenshot("apple-ui-专辑页")
        assertAmbientBackground(app.screenshot(), points: [(0.02, 0.30), (0.98, 0.30), (0.02, 0.55)], page: "歌单详情")
    }

    /// 页面背景必须是封面流动背景（有色），不能是纯黑/灰的系统底色。
    private func assertAmbientBackground(_ screenshot: XCUIScreenshot, points: [(CGFloat, CGFloat)], page: String) {
        let samples = points.map { sampleRGB(screenshot.image, nx: $0.0, ny: $0.1) }
        let vivid = samples.filter { rgb in
            let high = max(rgb.r, max(rgb.g, rgb.b))
            let low = min(rgb.r, min(rgb.g, rgb.b))
            return high >= 24 && high - low >= 8
        }
        XCTAssertGreaterThanOrEqual(vivid.count, 1, "\(page) 背景应显示封面流动背景而不是黑色底，采样=\(samples)")
    }

    func testBuild24PlayerBackgroundUsesCoverArtMetal() {
        openHelloFromSearch()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        let playPause = app.buttons["全屏播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [playing], timeout: 15)
        let elapsed = app.staticTexts["已播放时间"]
        let advancing = expectation(for: NSPredicate(format: "label != %@", "0:00"), evaluatedWith: elapsed)
        wait(for: [advancing], timeout: 10)

        let firstShot = app.screenshot()
        attach(firstShot, name: "build24播放页背景-1")
        Thread.sleep(forTimeInterval: 2.2)
        let secondShot = app.screenshot()
        attach(secondShot, name: "build24播放页背景-2")

        let points: [(CGFloat, CGFloat)] = [(0.02, 0.10), (0.98, 0.10), (0.02, 0.30),
                                            (0.98, 0.30), (0.02, 0.50), (0.98, 0.50),
                                            (0.02, 0.70), (0.98, 0.70), (0.02, 0.88),
                                            (0.98, 0.88)]
        let firstSamples = points.map { sampleRGB(firstShot.image, nx: $0.0, ny: $0.1) }
        let secondSamples = points.map { sampleRGB(secondShot.image, nx: $0.0, ny: $0.1) }
        let vivid = secondSamples.filter { rgb in
            let high = max(rgb.r, max(rgb.g, rgb.b))
            let low = min(rgb.r, min(rgb.g, rgb.b))
            return high >= 28 && high - low >= 10
        }
        XCTAssertGreaterThanOrEqual(vivid.count, 2, "播放页背景应显示封面色彩，实际采样=\(secondSamples)")
        let changed = zip(firstSamples, secondSamples).contains { pair in
            let old = pair.0
            let new = pair.1
            return abs(old.r - new.r) + abs(old.g - new.g) + abs(old.b - new.b) >= 6
        }
        XCTAssertTrue(changed, "播放页背景应持续流动，两帧采样未变化=\(firstSamples)/\(secondSamples)")
    }

    func testBuild24FullScreenLyricsShowWordFillMidLine() {
        openHelloFromSearch()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        let lyrics = app.buttons["展开歌词"]
        XCTAssertTrue(lyrics.waitForExistence(timeout: 8))
        lyrics.tap()
        XCTAssertTrue(app.buttons["关闭歌词"].waitForExistence(timeout: 5))

        let activeLine = app.descendants(matching: .any)["当前歌词行"]
        let found = activeLine.waitForExistence(timeout: 5)
        if found {
            let slider = app.sliders.firstMatch
            if slider.waitForExistence(timeout: 3) {
                slider.adjust(toNormalizedSliderPosition: 0.212)
            }
            let progress = waitForLyricProgress(activeLine, timeout: 6)
            attach(app.screenshot(), name: "build24全屏歌词")
            attach(app.screenshot(), name: "apple-ui-全屏歌词")
            XCTAssertNotNil(progress, "当前歌词行缺少擦亮进度")
            if let progress {
                XCTAssertGreaterThan(progress, 0.15, "截图应停在逐字擦亮中段")
                XCTAssertLessThan(progress, 0.90, "截图应停在逐字擦亮中段")
            }
        } else {
            attach(app.screenshot(), name: "build24全屏歌词")
            XCTFail("全屏歌词未暴露当前歌词行")
        }
    }

    func testBuild24LibraryLandscapeShowsCoverFlow() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["导航-资料库"].waitForExistence(timeout: 8))
        app.buttons["导航-资料库"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["我的收藏页面"].waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .landscapeLeft
        let coverFlow = app.descendants(matching: .any)["CodaCoverFlow"]
        let found = coverFlow.waitForExistence(timeout: 8)
        if found {
            let caption = app.staticTexts["封面流标题"]
            XCTAssertTrue(caption.waitForExistence(timeout: 5), "封面流应显示中间封面标题")
            XCTAssertEqual(caption.label, "喜欢的歌曲")
            Thread.sleep(forTimeInterval: 0.8)
            attach(XCUIScreen.main.screenshot(), name: "build24横屏资料库封面流")
        } else {
            attach(XCUIScreen.main.screenshot(), name: "build24横屏资料库封面流")
        }
        XCTAssertTrue(found, "横屏资料库应切换到 CodaCoverFlow")
    }

    func testBuild24SettingsShowsBundleVersion() {
        XCTAssertTrue(app.buttons["导航-资料库"].waitForExistence(timeout: 8))
        app.buttons["导航-资料库"].tap()
        let settings = app.buttons["音频设置"]
        XCTAssertTrue(settings.waitForExistence(timeout: 8))
        settings.tap()
        XCTAssertTrue(app.navigationBars["音频设置"].waitForExistence(timeout: 5))
        let version = app.staticTexts["版本号"]
        for _ in 0..<4 where !version.exists {
            app.swipeUp()
        }
        XCTAssertTrue(version.waitForExistence(timeout: 5), "设置页底部应显示版本号")
        XCTAssertTrue(version.label.hasPrefix("版本 0.1.0 (build "), "实际版本文案=\(version.label)")
        attach(app.screenshot(), name: "build24设置版本号")
    }

    func testBuild25CenteredLyricsCardAndFullscreenAmbientBackground() {
        openHelloFromSearch()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        let lyrics = app.buttons["展开歌词"]
        XCTAssertTrue(lyrics.waitForExistence(timeout: 8), "播放页歌词卡应存在")
        let cardFrame = CGRect(x: app.frame.minX,
                               y: app.frame.minY + app.frame.height * 0.87,
                               width: app.frame.width,
                               height: app.frame.height * 0.13)
        var cardShot = app.screenshot()
        var cardBounds: CGRect?
        for _ in 0..<25 {
            cardShot = app.screenshot()
            if let bounds = brightTextBounds(cardShot.image, region: cardFrame, screen: app.frame) {
                cardBounds = bounds
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        attach(cardShot, name: "build25歌词卡居中")
        XCTAssertNotNil(cardBounds, "歌词卡中没有找到可测量的白色歌词文字")
        if let bounds = cardBounds {
            let center = (bounds.minX + bounds.maxX) / 2
            XCTAssertLessThan(abs(center - 0.5), 0.06,
                              "播放页歌词卡文字应水平居中 center=\(center) bounds=\(bounds)")
        }

        lyrics.tap()
        XCTAssertTrue(app.buttons["关闭歌词"].waitForExistence(timeout: 5))
        let ambient = app.descendants(matching: .any)["CodaAmbientBackground"]
        XCTAssertTrue(ambient.waitForExistence(timeout: 5), "全屏歌词应复用播放器的 CodaAmbientBackground")

        let activeLine = app.descendants(matching: .any)["当前歌词行"]
        XCTAssertTrue(activeLine.waitForExistence(timeout: 5), "全屏歌词应显示当前歌词行")
        // The focused line sits at the 30% focus anchor; crop just that row so
        // the header and other lines do not skew the horizontal center.
        let fullRegion = CGRect(x: app.frame.minX,
                                y: app.frame.minY + app.frame.height * 0.31,
                                width: app.frame.width,
                                height: app.frame.height * 0.04)
        var first = app.screenshot()
        var fullBounds: CGRect?
        for _ in 0..<25 {
            first = app.screenshot()
            if let bounds = brightTextBounds(first.image, region: fullRegion, screen: app.frame) {
                fullBounds = bounds
                break
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        attach(first, name: "build25全屏歌词背景-1")
        XCTAssertNotNil(fullBounds, "全屏歌词中没有找到可测量的白色歌词文字")
        if let bounds = fullBounds {
            let center = (bounds.minX + bounds.maxX) / 2
            XCTAssertLessThan(abs(center - 0.5), 0.06,
                              "全屏歌词文字应水平居中 center=\(center) bounds=\(bounds)")
        }

        Thread.sleep(forTimeInterval: 2.1)
        let second = app.screenshot()
        attach(second, name: "build25全屏歌词背景-2")
        let points: [(CGFloat, CGFloat)] = [(0.02, 0.30), (0.98, 0.30), (0.02, 0.55),
                                            (0.98, 0.55), (0.98, 0.80)]
        let firstSamples = points.map { sampleRGB(first.image, nx: $0.0, ny: $0.1) }
        let secondSamples = points.map { sampleRGB(second.image, nx: $0.0, ny: $0.1) }
        let changed = zip(firstSamples, secondSamples).contains { pair in
            let old = pair.0
            let new = pair.1
            return abs(old.r - new.r) + abs(old.g - new.g) + abs(old.b - new.b) >= 6
        }
        XCTAssertTrue(changed, "全屏歌词背景隔 2 秒应有流动变化 samples=\(firstSamples)/\(secondSamples)")
    }

    func testBuild25LibraryLandscapeRotationChangesGeometry() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["导航-资料库"].waitForExistence(timeout: 8))
        app.buttons["导航-资料库"].tap()
        let page = app.descendants(matching: .any)["我的收藏页面"]
        XCTAssertTrue(page.waitForExistence(timeout: 8))
        let before = page.frame
        XCUIDevice.shared.orientation = .landscapeLeft
        let coverFlow = app.descendants(matching: .any)["CodaCoverFlow"]
        let found = coverFlow.waitForExistence(timeout: 8)
        if found {
            XCTAssertTrue(app.staticTexts["封面流标题"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.8)
        }
        attach(XCUIScreen.main.screenshot(), name: "build25横屏资料库封面流")
        XCTAssertTrue(found, "支持方向时应跟随设备旋转并显示封面流；旋转前 frame=\(before)")
    }

    private func brightTextBounds(_ image: UIImage, region: CGRect, screen: CGRect) -> CGRect? {
        guard let cg = image.cgImage, screen.width > 0, screen.height > 0 else { return nil }
        let width = 320
        let height = max(1, Int(CGFloat(width) * CGFloat(cg.height) / CGFloat(cg.width)))
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let context = CGContext(data: &pixels, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
        let nx0 = max(0, (region.minX - screen.minX) / screen.width)
        let nx1 = min(1, (region.maxX - screen.minX) / screen.width)
        let ny0 = max(0, (region.minY - screen.minY) / screen.height)
        let ny1 = min(1, (region.maxY - screen.minY) / screen.height)
        let xStart = max(0, Int(nx0 * CGFloat(width)))
        let xEnd = min(width - 1, Int(nx1 * CGFloat(width)))
        let yStart = max(0, Int(ny0 * CGFloat(height)))
        let yEnd = min(height - 1, Int(ny1 * CGFloat(height)))
        guard xStart <= xEnd, yStart <= yEnd else { return nil }
        var minX = width, maxX = -1, count = 0
        for y in yStart...yEnd {
            let base = y * width * 4
            for x in xStart...xEnd {
                let offset = base + x * 4
                if pixels[offset] > 160, pixels[offset + 1] > 160, pixels[offset + 2] > 160 {
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    count += 1
                }
            }
        }
        guard maxX >= minX, count >= 8 else { return nil }
        return CGRect(x: CGFloat(minX) / CGFloat(width), y: 0,
                      width: CGFloat(maxX - minX) / CGFloat(width), height: 1)
    }

    private func waitForLyricProgress(_ element: XCUIElement, timeout: TimeInterval) -> Double? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let value = element.value as? String, let progress = Double(value),
               progress > 0.15, progress < 0.90 {
                return progress
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.15))
        }
        return (element.value as? String).flatMap(Double.init)
    }

    private func sampleRGB(_ image: UIImage, nx: CGFloat, ny: CGFloat) -> (r: Int, g: Int, b: Int) {
        guard let cg = image.cgImage else { return (0, 0, 0) }
        let x = max(0, min(cg.width - 1, Int(CGFloat(cg.width - 1) * nx)))
        let y = max(0, min(cg.height - 1, Int(CGFloat(cg.height - 1) * ny)))
        guard let crop = cg.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)) else { return (0, 0, 0) }
        var pixels = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixels, width: 1, height: 1, bitsPerComponent: 8,
                                      bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return (0, 0, 0) }
        context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return (Int(pixels[0]), Int(pixels[1]), Int(pixels[2]))
    }

    private func attach(_ screenshot: XCUIScreenshot, name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "ApuMusic-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func screenshot(_ name: String) {
        attach(app.screenshot(), name: name)
    }
}
