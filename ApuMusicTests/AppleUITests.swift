import SwiftUI
import XCTest
@testable import ApuMusic

final class AppleUITests: XCTestCase {
    func testAppleTokensMatchTheThreeClientSpec() {
        XCTAssertEqual(AppleTokens.Ambient.coverSize, 320)
        XCTAssertEqual(AppleTokens.Ambient.sourceBlur, 14)
        XCTAssertEqual(AppleTokens.Ambient.cssBlurEquivalent, 70)
        XCTAssertEqual(AppleTokens.Ambient.saturate, 1.6, accuracy: 0.001)
        XCTAssertEqual(AppleTokens.Ambient.brightness, 0.72, accuracy: 0.001)
        XCTAssertEqual(AppleTokens.Ambient.crossfade, 0.8, accuracy: 0.001)
        XCTAssertEqual(AppleTokens.Typography.pageTitle, 34)
        XCTAssertEqual(AppleTokens.Typography.groupTitle, 22)
        XCTAssertEqual(AppleTokens.Radius.card, 16)
        XCTAssertEqual(AppleTokens.Radius.coverLarge, 12)
    }

    func testAccentIsTheSingleRedAndGlassHasSpecValues() {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(AppleTokens.accent).getRed(&r, green: &g, blue: &b, alpha: &a)
        XCTAssertEqual(Double(r), 1.0, accuracy: 0.01)
        XCTAssertEqual(Double(g), 55.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(Double(b), 95.0 / 255.0, accuracy: 0.01)
        var gr: CGFloat = 0, gg: CGFloat = 0, gb: CGFloat = 0, ga: CGFloat = 0
        UIColor(AppleTokens.Glass.background).getRed(&gr, green: &gg, blue: &gb, alpha: &ga)
        XCTAssertEqual(Double(gr), 34.0 / 255.0, accuracy: 0.01)
        XCTAssertEqual(Double(ga), 0.74, accuracy: 0.01)
    }

    func testGlobalAmbientAndGlassViewsBuild() {
        let ambient = GlobalAmbientBackground(artworkURL: nil, fallbackURL: nil, isPlaying: false)
        _ = ambient.body
        _ = Color.clear.appleGlass(cornerRadius: AppleTokens.Radius.card)
        _ = Button("频道") {}.buttonStyle(ApplePillButtonStyle())
        _ = Button(action: {}) { Image(systemName: "magnifyingglass") }
            .buttonStyle(AppleCircleGlassButtonStyle(size: 52))
        XCTAssertTrue(true)
    }

    /// 阶段0回归：除 CodaAmbientBackground 自身底色外，页面不得再铺不透明黑底遮住全局封面流动背景；
    /// 也不得残留旧 Spotify 绿色，FM 必须复用全局背景。
    func testPagesDoNotOpaqueBlackOutGlobalAmbientOrUseLegacyGreen() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic")
        func source(_ name: String) throws -> String {
            try String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)
        }
        let app = try source("ApuMusicApp.swift")
        XCTAssertFalse(app.contains(".background(Color.black)"), "页面级黑底会遮住 GlobalAmbientBackground")
        XCTAssertFalse(app.contains("Color(red: 0.72, green: 0.92, blue: 0.56)"), "仍残留旧绿色强调色")
        // build35: NavigationStack 自带不透明黑底，页面根视图必须自己铺封面流动背景。
        let ambient = try source("GlobalAmbientBackground.swift")
        XCTAssertTrue(ambient.contains("struct ScreenAmbientBackground"), "缺少页面内封面流动背景修饰器")
        XCTAssertGreaterThanOrEqual(app.components(separatedBy: ".screenAmbientBackground()").count - 1, 10,
                                    "首页/资料库/歌单/已下载等 NavigationStack 页面都应挂 screenAmbientBackground")
        let coverFlow = try source("CodaCoverFlow.swift")
        XCTAssertFalse(coverFlow.contains(".background(Color.black)"), "横屏封面流不应铺黑底")
        let coverFlowLines = coverFlow.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        XCTAssertFalse(coverFlowLines.contains("Color.black"), "横屏封面流根视图不应铺黑底")
        let importSheet = try source("PlaylistImport.swift")
        XCTAssertFalse(importSheet.contains(".background(Color.black)"), "导入歌单页不应铺黑底")
        let fm = try source("FmScreen.swift")
        XCTAssertTrue(fm.contains("GlobalAmbientBackground"), "FM 必须复用全局封面流动背景")
        XCTAssertFalse(fm.contains("1DB954") || fm.contains("#1DB954"), "FM 不得残留 Spotify 绿色")
    }

    /// Hark 评审：accent 只允许出现在当前 Tab、当前播放行/红心白名单位置。
    func testAccentOnlyAppearsInWhitelistedLocations() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic")
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        var usages: [String] = []
        for file in files {
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines)
            for (index, line) in lines.enumerated() {
                if line.contains("AppleTokens.accent") || line.contains("ApuTheme.accent")
                    || line.contains("SpotifyTheme.accent") || line.contains("Color.pink")
                    || line.contains("FF375F") || line.contains("accentSoft") {
                    usages.append("\(file.lastPathComponent):\(index + 1):\(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
        func allowed(_ entry: String) -> Bool {
            if entry.hasPrefix("AppleDesignTokens.swift:") {
                return entry.contains("static let accent = Color(hex: 0xFF375F)")
            }
            if entry.hasPrefix("ApuMusicApp.swift:") {
                return entry.contains("selectedTab == index ? AppleTokens.accent")
                    || entry.contains("isFavorite ? AppleTokens.accent")
                    || entry.contains("player.current?.id == track.id ? AppleTokens.accent")
            }
            if entry.hasPrefix("FmScreen.swift:") {
                return entry.contains("favorites.contains($0)") && entry.contains("AppleTokens.accent")
            }
            return false
        }
        let violations = usages.filter { !allowed($0) }
        XCTAssertTrue(violations.isEmpty, "accent 出现在非白名单位置: \(violations)")
        XCTAssertEqual(usages.filter { $0.hasPrefix("AppleDesignTokens.swift:") }.count, 1)
    }

    func testNoLegacyHardcodedPaletteColors() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic")
        let files = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" && $0.lastPathComponent != "CodaMetalBackground.swift" }
        let banned = ["Color.pink", "Color.orange", "Color.gray", "0x2E2A24", "1DB954", "Color(white: 0.09)", "Color(white: 0.16)"]
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            for token in banned {
                XCTAssertFalse(source.contains(token), "\(file.lastPathComponent) 仍含硬编码颜色 \(token)")
            }
        }
    }

    func testRecentCoverPersistsForColdLaunchAndPausedState() {
        let old = UserDefaults.standard.string(forKey: RecentArtworkStore.key)
        defer {
            if let old { UserDefaults.standard.set(old, forKey: RecentArtworkStore.key) }
            else { UserDefaults.standard.removeObject(forKey: RecentArtworkStore.key) }
        }
        UserDefaults.standard.removeObject(forKey: RecentArtworkStore.key)
        XCTAssertNil(RecentArtworkStore.last)
        let url = URL(string: "https://example.com/recent-cover.jpg")!
        RecentArtworkStore.remember(url)
        XCTAssertEqual(RecentArtworkStore.last?.absoluteString, url.absoluteString)
        let source = try? String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic/GlobalAmbientBackground.swift"), encoding: .utf8)
        XCTAssertTrue(source?.contains("RecentArtworkStore.last") == true)
    }

    func testFMReunionLineFormatsBeijingYearMonth() throws {
        XCTAssertEqual(FmPoolTrack.reunionText(likedAtMS: 1740844800000), "2025 年 3 月你喜欢过它")
        XCTAssertNil(FmPoolTrack.reunionText(likedAtMS: 0))
        XCTAssertNil(FmPoolTrack.reunionText(likedAtMS: nil))
        let json = #"{"spotify_id":"s1","title":"T","artist":"A","album":"","duration":100,"cover":"","platform":"tencent","source_id":"src","tier":"A","liked_at":1740844800000}"#
        let track = try JSONDecoder().decode(FmPoolTrack.self, from: Data(json.utf8))
        XCTAssertEqual(track.likedAt, 1740844800000)
        let fmSource = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic/FmScreen.swift"), encoding: .utf8)
        XCTAssertTrue(fmSource.contains("FmPoolTrack.reunionText"), "FM 封面下应显示旧歌重逢时间行")
    }

    func testLosslessDetailUsesActualSourceResolutionOrOmitsUnknownNumbers() {
        XCTAssertEqual(PlaybackQualityDetail.label(quality: "无损", bitDepth: 16, sampleRate: 44100), "无损 · 16-bit · 44.1 kHz")
        XCTAssertEqual(PlaybackQualityDetail.label(quality: "无损", bitDepth: 24, sampleRate: 96000), "无损 · 24-bit · 96 kHz")
        XCTAssertEqual(PlaybackQualityDetail.label(quality: "无损", bitDepth: nil, sampleRate: nil), "无损")
        XCTAssertEqual(PlaybackQualityDetail.label(quality: "无损", bitDepth: 0, sampleRate: 0), "无损")
        XCTAssertFalse(PlaybackQualityDetail.label(quality: "无损", bitDepth: 16, sampleRate: 48000).contains("24-bit"))
        XCTAssertEqual(PlaybackQualityDetail.label(quality: "320k", bitDepth: nil, sampleRate: nil), "320k")
    }

    func testPlayerCoverTransitionLivesInShellInsteadOfSheet() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic/ApuMusicApp.swift"), encoding: .utf8)
        XCTAssertFalse(source.contains(".sheet(isPresented: $playerPresented)"))
        XCTAssertFalse(source.contains("matchedGeometryEffect(id: \"applePlayerCover\""),
                       "iOS 26 真机 matchedGeometryEffect 会让迷你条封面错位、播放页海报消失")
        XCTAssertTrue(source.contains("closePlayer:"))
        XCTAssertTrue(source.contains("播放器全屏叠层"))
    }

    func testDiscardableResultBelongsToChannelSelectionNotLikedTimestamp() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic/Player.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("@discardableResult\n    func selectFmChannel"))
        let liked = try XCTUnwrap(source.range(of: "func fmLikedAtMS"))
        let channel = try XCTUnwrap(source.range(of: "func selectFmChannel"))
        XCTAssertLessThan(liked.lowerBound, channel.lowerBound)
    }

    func testNowPlayingHasCoverScaleVolumeQualityAndStableCover() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("ApuMusic/ApuMusicApp.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("scaleEffect(player.isPlaying ? 1 : 0.85)"), "暂停封面应缩到 0.85")
        XCTAssertTrue(source.contains("音量条"), "播放页应有音量条")
        XCTAssertTrue(source.contains("无损 · 24-bit"), "进度条中间应显示音质标")
        XCTAssertTrue(source.contains(".accessibilityLabel(\"歌曲封面\")"), "播放页封面应独立渲染并带封面标识")
        XCTAssertFalse(source.contains("matchedGeometryEffect(id: \"applePlayerCover\""),
                       "不能用跨层级 matchedGeometryEffect（真机 iOS 26 海报会消失）")
        XCTAssertFalse(source.contains("Color.orange"), "迷你条报错不应使用 orange")
    }
}
