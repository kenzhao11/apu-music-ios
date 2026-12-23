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
}
