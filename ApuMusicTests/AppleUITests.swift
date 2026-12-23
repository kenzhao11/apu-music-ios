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
}
