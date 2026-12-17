import CoreGraphics
import Metal
import UIKit
import XCTest
@testable import ApuMusic

final class CodaBuild24Tests: XCTestCase {
    func testBuild24CoverFlowSpecMatchesFinalParameters() {
        let side = CodaCoverFlowSpec.centerSide(landscapeWidth: 926, landscapeHeight: 428)
        XCTAssertEqual(side, CGFloat(428 * 0.66), accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.centerSide(landscapeWidth: 700, landscapeHeight: 900), CGFloat(700 * 0.46), accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.centerHeightFraction, 0.66, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.centerWidthFraction, 0.46, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.centerYFraction, 0.46, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.sideRotationDegrees, 66, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.sideScale, 0.9, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.firstSideOffsetRatio, 0.62, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.nextSideOffsetIncrement, 0.25, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.reflectionHeightFraction, 0.42, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.transitionRatio, 0.42, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.m34Factor, -0.24, accuracy: 0.001)

        XCTAssertEqual(CodaCoverFlowSpec.offset(distance: 1, coverSide: 200), 124, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.offset(distance: 2, coverSide: 200), 174, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.offset(distance: -3, coverSide: 200), -224, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.rotationDegrees(distance: 1), 66, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.rotationDegrees(distance: -1), -66, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.rotationDegrees(distance: 4), 66, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.scale(distance: 0), 1, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.scale(distance: 1), 0.9, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.scale(distance: 4), 0.9, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.darkening(distance: 0), 0, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.darkening(distance: 1), 0.16, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.darkening(distance: 2), 0.21, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.darkening(distance: 10), 0.60, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.reflectionHeight(coverSide: 200), 84, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowSpec.transitionDistance(coverSide: 200), 84, accuracy: 0.001)

        let tracker = CodaCoverFlowTracker(count: 5, index: 0)
        let step = CodaCoverFlowSpec.transitionDistance(coverSide: 200)
        XCTAssertEqual(tracker.nearestIndex(base: 0, translation: -30, spacing: step), 0)
        XCTAssertEqual(tracker.nearestIndex(base: 0, translation: -50, spacing: step), 1)
        XCTAssertEqual(tracker.nearestIndex(base: 4, translation: -500, spacing: step), 4)
    }

    func testBuild24BackgroundMetalShaderBuildsPipeline() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "Metal simulator device must be available")
        let pipeline = try CodaMetalBackgroundView.makeRenderPipeline(device: device)
        XCTAssertNotNil(pipeline)
    }

    func testBuild24BackgroundSettingsAndBlurBuilder() {
        XCTAssertEqual(CodaBackgroundSettings.maxTextureSide, 320)
        XCTAssertEqual(CodaBackgroundSettings.blurRadius, 14)
        XCTAssertEqual(CodaBackgroundSettings.crossfadeSeconds, 0.8, accuracy: 0.001)
        XCTAssertEqual(CodaBackgroundSettings.saturation, 1.6, accuracy: 0.001)
        XCTAssertEqual(CodaBackgroundSettings.brightness, 0.73, accuracy: 0.001)
        XCTAssertEqual(CodaBackgroundSettings.maxBrightness, 0.7, accuracy: 0.001)
        XCTAssertEqual(CodaBackgroundSettings.targetFramesPerSecond, 30)

        let width = 640
        let height = 320
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        context.setFillColor(UIColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let source = context.makeImage()!
        let blurred = CodaBackgroundTextureBuilder.blurredCGImage(from: source)
        XCTAssertNotNil(blurred)
        XCTAssertEqual(blurred?.width, 320)
        XCTAssertEqual(blurred?.height, 160)
    }

    func testBuild24KaraokeLineLevelSegmentsDivideCharacterTimeEvenly() {
        let line = LyricLine(start: 0, end: 12, words: [
            LyricWord(start: 0, end: 12, text: "逐字填充")
        ])
        let segments = CodaKaraokeTiming.segments(forLineAt: 0, in: [line])
        XCTAssertEqual(segments.mode, .lineLevel)
        XCTAssertEqual(segments.normalizedWordCount, 1)
        XCTAssertEqual(segments.glyphs.map(\.text), ["逐", "字", "填", "充"])
        XCTAssertEqual(segments.glyphs.map(\.start), [0, 3, 6, 9])
        XCTAssertEqual(segments.glyphs.map(\.end), [3, 6, 9, 12])

        let mid = CodaKaraokeTiming.progress(for: segments.glyphs[0], position: 1.5)
        XCTAssertGreaterThan(mid, 0.5)
        XCTAssertLessThan(mid, 1)
        XCTAssertEqual(CodaKaraokeTiming.progress(for: segments.glyphs[0], position: 3), 1, accuracy: 0.0001)
        XCTAssertEqual(CodaKaraokeTiming.progress(for: segments.glyphs[1], position: 3), 0, accuracy: 0.001)
        let longWordProgress = CodaKaraokeStyle.easedFill(rawProgress: 0.5, duration: 4)
        let shortWordProgress = CodaKaraokeStyle.easedFill(rawProgress: 0.5, duration: 0.3)
        XCTAssertGreaterThan(longWordProgress, shortWordProgress)
        XCTAssertEqual(CodaKaraokeStyle.easedFill(rawProgress: 1, duration: 4), 1, accuracy: 0.0001)
    }

    func testBuild24KaraokeWordMissingTimingFallsBackByLine() {
        let wordsLine = LyricLine(start: 0, end: 4, words: [
            LyricWord(start: 0, end: 1.5, text: "逐"),
            LyricWord(start: 1.5, end: 4, text: "字")
        ])
        let wordSegments = CodaKaraokeTiming.segments(forLineAt: 0, in: [wordsLine])
        XCTAssertEqual(wordSegments.mode, .word)
        XCTAssertEqual(wordSegments.glyphs.count, 2)
        XCTAssertEqual(wordSegments.normalizedWordCount, 2)

        let repairable = LyricLine(start: 0, end: 5, words: [
            LyricWord(start: 0, end: .nan, text: "坏")
        ])
        let repaired = CodaKaraokeTiming.segments(forLineAt: 0, in: [repairable])
        XCTAssertEqual(repaired.mode, .lineLevel)
        XCTAssertEqual(repaired.glyphs.count, 1)
        XCTAssertEqual(repaired.glyphs[0].end, 5, accuracy: 0.001)

        let unfixable = LyricLine(start: 5, end: 5, words: [
            LyricWord(start: 5, end: 4, text: "坏")
        ])
        let fallback = CodaKaraokeTiming.segments(forLineAt: 0, in: [unfixable])
        XCTAssertEqual(fallback.mode, .fallback)
    }

    func testBuild24KaraokeStyleMatchesAppleMusicStyle() {
        XCTAssertEqual(CodaKaraokeStyle.activeOpacity, 0.76, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveOpacity, 0.25, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveScale, 0.98, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.focusAnchorY, 0.30, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveOpacity(distance: 1), 0.25, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveOpacity(distance: 2), 0.225, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveOpacity(distance: 6), 0.10, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveBlur(distance: 1), 0, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveBlur(distance: 2), 0.6, accuracy: 0.001)
        XCTAssertEqual(CodaKaraokeStyle.inactiveBlur(distance: 6), 4.0, accuracy: 0.001)
        for distance in 0...8 {
            let delay = CodaKaraokeStyle.lineDelay(distance: distance)
            XCTAssertGreaterThanOrEqual(delay, 0.025)
            XCTAssertLessThanOrEqual(delay, 0.05)
        }
        XCTAssertEqual(CodaKaraokeStyle.maskStops(progress: 0).count, 2)
        XCTAssertGreaterThanOrEqual(CodaKaraokeStyle.maskStops(progress: 0.5).count, 3)
        XCTAssertEqual(CodaKaraokeStyle.maskStops(progress: 1).count, 2)
        XCTAssertNotNil(CodaKaraokeStyle.lineAnimation(distance: 1, reduceMotion: false))
        XCTAssertNotNil(CodaKaraokeStyle.lineAnimation(distance: 1, reduceMotion: true))
    }

    @MainActor
    func testBuild24PaletteExtractsRealImageColorsAndAppVersionFormat() async {
        let width = 64
        let height = 64
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)!
        context.setFillColor(UIColor(red: 0.9, green: 0.15, blue: 0.1, alpha: 1).cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let image = UIImage(cgImage: context.makeImage()!)
        let palette = CoverColorExtractor.palette(from: image)
        XCTAssertGreaterThanOrEqual(palette.colors.count, 3)
        XCTAssertLessThanOrEqual(palette.colors.count, 4)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        XCTAssertTrue(palette.primary.getRed(&red, green: &green, blue: &blue, alpha: &alpha))
        XCTAssertGreaterThan(red, 0.7)
        XCTAssertLessThan(green, 0.35)
        XCTAssertLessThan(blue, 0.25)

        XCTAssertEqual(AppVersion.displayString(shortVersion: "0.1.0", build: "24"),
                       "版本 0.1.0 (build 24)")
        XCTAssertEqual(AppVersion.displayString(shortVersion: "0.1.0", build: " "),
                       "版本 0.1.0")
    }
}
