import UIKit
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

    /// build21: 从搜索页打开 Hello 并等它进入播放（旧首页入口已移除，
    /// 播放相关断言保持不变，只是入场路径换成搜索标签）。
    private func openHelloFromSearch() {
        app.buttons["导航-搜索"].tap()
        let searchField = app.descendants(matching: .any)["搜索输入框"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 5))
        // build21 冷启动默认 FM 在播，进入搜索页后输入框的键盘焦点有时姗姗来迟：
        // 等键盘出现并点一下输入框再打字（run 49135123189 焦点未就绪打字合成失败）。
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        searchField.tap()
        searchField.typeText("hello")
        let firstHello = app.buttons.matching(identifier: "歌曲-Hello").element(boundBy: 0)
        XCTAssertTrue(firstHello.waitForExistence(timeout: 8))
        firstHello.tap()
    }

    /// build21: 标签栏只有 FM/搜索/我的收藏三个；默认停在 FM 且冷启动自动开播。
    func testBuild21TabBarHasThreeTabsDefaultsToFmAndColdStartPlays() {
        // 冷启动默认 FM 页（不再是首页），且无需点任何按钮就已开播。
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 15))
        let playPause = app.buttons["FM播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [playing], timeout: 15)
        screenshot("FM入口")

        XCTAssertTrue(app.buttons["导航-FM"].exists)
        XCTAssertTrue(app.buttons["导航-搜索"].exists)
        XCTAssertTrue(app.buttons["我的收藏"].exists)
        XCTAssertFalse(app.buttons["导航-首页"].exists, "首页标签必须从标签栏移除")
    }

    func testHomeRecommendationsAndSearchResultsAndPlayback() {
        // build21 入场改版：冷启动默认 FM，先切搜索标签再走原搜索→播放断言。
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 15))
        app.buttons["导航-搜索"].tap()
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
        // build21: 首页已不在标签栏，搜索从搜索标签进入；取消回到默认 FM 标签。
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 15))
        app.buttons["导航-搜索"].tap()
        let field = app.descendants(matching: .any)["搜索输入框"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertTrue(field.isHittable)
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        field.typeText("Adele")
        XCTAssertTrue(app.buttons["最佳艺人结果"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons.matching(identifier: "歌曲-Hello").firstMatch.waitForExistence(timeout: 12))
        app.buttons["取消搜索"].tap()
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 5))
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
        // build21: FM 是冷启动默认标签，先等它出现再走原断言（点 FM 标签仍保留）。
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 15))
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
        XCTAssertTrue(app.buttons["我的收藏"].waitForExistence(timeout: 8))
        app.buttons["我的收藏"].tap()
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
        XCTAssertTrue(app.buttons["我的收藏"].waitForExistence(timeout: 8))
        app.buttons["我的收藏"].tap()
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
        XCTAssertTrue(app.buttons["我的收藏"].waitForExistence(timeout: 8))
        app.buttons["我的收藏"].tap()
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

    func testBuild30PlayerLandscapeCoverFlowAndPortraitUnchanged() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        openHelloFromSearch()
        XCTAssertTrue(app.buttons["收起播放器"].waitForExistence(timeout: 8))
        let playPause = app.buttons["全屏播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [playing], timeout: 15)
        attach(app.screenshot(), name: "build30竖屏播放页")

        XCUIDevice.shared.orientation = .landscapeLeft
        let coverFlow = app.descendants(matching: .any)["CodaCoverFlow"]
        let found = coverFlow.waitForExistence(timeout: 15)
        if found {
            let caption = app.staticTexts["封面流标题"]
            XCTAssertTrue(caption.waitForExistence(timeout: 8), "播放页横屏封面流应显示当前歌名")
            XCTAssertEqual(caption.label, "Hello")
            let landscapePlay = app.buttons["播放页封面流播放控制"]
            XCTAssertTrue(landscapePlay.waitForExistence(timeout: 5), "播放页横屏底部应有播放控制")
            XCTAssertTrue(app.buttons["播放页封面流上一首"].exists, "播放页横屏底部应有上一首")
            XCTAssertTrue(app.buttons["播放页封面流下一首"].exists, "播放页横屏底部应有下一首")
            let centerCard = coverFlow.buttons["Hello"].firstMatch
            if centerCard.waitForExistence(timeout: 3) {
                let before = landscapePlay.label
                centerCard.tap()
                let toggled = expectation(for: NSPredicate(format: "label != %@", before), evaluatedWith: landscapePlay)
                wait(for: [toggled], timeout: 5)
                centerCard.tap()
                let restored = expectation(for: NSPredicate(format: "label == %@", before), evaluatedWith: landscapePlay)
                wait(for: [restored], timeout: 5)
            }
            Thread.sleep(forTimeInterval: 0.8)
        }
        attach(XCUIScreen.main.screenshot(), name: "build30横屏播放页封面流")
        XCTAssertTrue(found, "播放页横屏应切换为 CodaCoverFlow 封面流")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.buttons["全屏播放控制"].waitForExistence(timeout: 5), "转回竖屏应恢复原播放页")
        XCTAssertTrue(app.buttons["展开歌词"].exists, "转回竖屏应保留歌词卡")
    }

    func testBuild30FmLandscapeCoverFlowAndPortraitUnchanged() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 15))
        let playPause = app.buttons["FM播放控制"]
        XCTAssertTrue(playPause.waitForExistence(timeout: 8))
        let playing = expectation(for: NSPredicate(format: "label == %@", "暂停"), evaluatedWith: playPause)
        wait(for: [playing], timeout: 15)
        attach(app.screenshot(), name: "build30竖屏FM")

        XCUIDevice.shared.orientation = .landscapeLeft
        let coverFlow = app.descendants(matching: .any)["CodaCoverFlow"]
        let found = coverFlow.waitForExistence(timeout: 8)
        if found {
            let caption = app.staticTexts["封面流标题"]
            XCTAssertTrue(caption.waitForExistence(timeout: 5), "FM 横屏封面流应显示当前歌名")
            let currentTitle = caption.label
            XCTAssertTrue(currentTitle.hasPrefix("FM Song"), "FM 横屏当前歌应为 FM 曲目，实际=\(currentTitle)")
            let landscapePlay = app.buttons["FM封面流播放控制"]
            XCTAssertTrue(landscapePlay.waitForExistence(timeout: 5), "FM 横屏底部应有播放控制")
            let next = app.buttons["FM封面流下一首"]
            XCTAssertTrue(next.waitForExistence(timeout: 5), "FM 横屏底部应有下一首")
            next.tap()
            let changed = expectation(for: NSPredicate(format: "label != %@", currentTitle), evaluatedWith: caption)
            wait(for: [changed], timeout: 8)
            Thread.sleep(forTimeInterval: 0.8)
        }
        attach(XCUIScreen.main.screenshot(), name: "build30横屏FM封面流")
        XCTAssertTrue(found, "FM 横屏应切换为 CodaCoverFlow 封面流")

        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.staticTexts["阿噗FM"].waitForExistence(timeout: 5), "转回竖屏应恢复原 FM 页")
        XCTAssertTrue(app.buttons["FM播放控制"].waitForExistence(timeout: 5), "转回竖屏应保留原 FM 播放控制")
    }

    func testBuild30LibraryLandscapeCoverFlowStillWorks() {
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        XCTAssertTrue(app.buttons["我的收藏"].waitForExistence(timeout: 8))
        app.buttons["我的收藏"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["我的收藏页面"].waitForExistence(timeout: 8))
        XCUIDevice.shared.orientation = .landscapeLeft
        let coverFlow = app.descendants(matching: .any)["CodaCoverFlow"]
        let found = coverFlow.waitForExistence(timeout: 8)
        if found {
            XCTAssertTrue(app.staticTexts["封面流标题"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.8)
        }
        attach(XCUIScreen.main.screenshot(), name: "build30横屏资料库封面流")
        XCTAssertTrue(found, "收藏页横屏封面流仍应正常")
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
