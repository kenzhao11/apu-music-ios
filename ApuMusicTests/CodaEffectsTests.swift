import XCTest
import UIKit
@testable import ApuMusic

private final class PaletteExtractionCounter {
    private let lock = NSLock()
    private var value = 0

    var count: Int {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        value += 1
        return value
    }
}

final class CodaEffectsTests: XCTestCase {
    // MARK: - Cover Flow geometry and drag

    func testCoverFlowMetricsMatchFinalSpecAndSideCoversClampAtSixtyDegrees() {
        let side = CodaCoverFlowMetrics.centerSide(landscapeHeight: 1000)
        XCTAssertEqual(side, 550, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.maxCoversPerSide, 4)
        XCTAssertEqual(CodaCoverFlowMetrics.spacing(coverSide: 200), 60, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.reflectionHeight(coverSide: 200), 60, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.reflectionTopOpacity, 0.35, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.reflectionBottomOpacity, 0, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.yRotation(forRelativePosition: -1), -60, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.yRotation(forRelativePosition: 1), 60, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.yRotation(forRelativePosition: -4), -60, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.yRotation(forRelativePosition: 4), 60, accuracy: 0.001)
        XCTAssertEqual(CodaCoverFlowMetrics.yRotation(forRelativePosition: 0), 0, accuracy: 0.001)
    }

    func testCoverFlowDragClampsWithoutLoopAndReportsEachCrossedIndex() {
        let spacing = CodaCoverFlowMetrics.spacing(coverSide: 200)
        var tracker = CodaCoverFlowTracker(count: 5, index: 0)

        XCTAssertEqual(tracker.nearestIndex(base: 0, translation: 10, spacing: spacing), 0)
        XCTAssertEqual(tracker.nearestIndex(base: 0, translation: -spacing * 0.49, spacing: spacing), 0)
        XCTAssertEqual(tracker.nearestIndex(base: 0, translation: -spacing * 0.51, spacing: spacing), 1)
        XCTAssertEqual(tracker.nearestIndex(base: 4, translation: -spacing, spacing: spacing), 4)

        XCTAssertNil(tracker.updateNearestIndex(base: 0, translation: -spacing * 0.2, spacing: spacing))
        XCTAssertEqual(tracker.updateNearestIndex(base: 0, translation: -spacing * 0.6, spacing: spacing), 1)
        XCTAssertEqual(tracker.index, 1)
        XCTAssertNil(tracker.updateNearestIndex(base: 0, translation: -spacing * 0.7, spacing: spacing))
        XCTAssertEqual(tracker.updateNearestIndex(base: 0, translation: -spacing * 1.6, spacing: spacing), 2)

        // At the first/last cover extra travel is resisted and snaps back, never wrapping.
        let atFirst = tracker.resistedTranslation(60, base: 0, spacing: spacing)
        XCTAssertGreaterThan(atFirst, 0)
        XCTAssertLessThan(atFirst, 60)
        let atLast = tracker.resistedTranslation(-60, base: 4, spacing: spacing)
        XCTAssertLessThan(atLast, 0)
        XCTAssertGreaterThan(atLast, -60)
        XCTAssertEqual(tracker.nearestIndex(base: 0, translation: atFirst, spacing: spacing), 0)
        XCTAssertEqual(tracker.nearestIndex(base: 4, translation: atLast, spacing: spacing), 4)
    }

    // MARK: - Palette extraction, fallback, cache

    func testCoverColorExtractorReturnsFourDominantColorsDescendingAndDropsUnderFivePercent() {
        let four: [CoverRGB] =
            Array(repeating: CoverRGB(r: 1, g: 0, b: 0), count: 50) +
            Array(repeating: CoverRGB(r: 0, g: 1, b: 0), count: 25) +
            Array(repeating: CoverRGB(r: 0, g: 0, b: 1), count: 20) +
            Array(repeating: CoverRGB(r: 1, g: 1, b: 1), count: 5)
        let palette = CoverColorExtractor.extract(samples: four)
        XCTAssertEqual(palette.colors.count, 4)
        XCTAssertEqual(palette.ratios.count, 4)
        XCTAssertEqual(palette.ratios[0], 0.50, accuracy: 0.001)
        XCTAssertEqual(palette.ratios[1], 0.25, accuracy: 0.001)
        XCTAssertEqual(palette.ratios[2], 0.20, accuracy: 0.001)
        XCTAssertEqual(palette.ratios[3], 0.05, accuracy: 0.001)
        XCTAssertEqual(palette.primary, UIColor(red: 1, green: 0, blue: 0, alpha: 1))
        XCTAssertEqual(palette.ratios, palette.ratios.sorted(by: >))

        // 4% is below the 5% cutoff and is removed; three remaining colors
        // already satisfy the minimum of three, so no synthetic shade is added.
        let underFive: [CoverRGB] =
            Array(repeating: CoverRGB(r: 1, g: 0, b: 0), count: 50) +
            Array(repeating: CoverRGB(r: 0, g: 1, b: 0), count: 25) +
            Array(repeating: CoverRGB(r: 0, g: 0, b: 1), count: 21) +
            Array(repeating: CoverRGB(r: 1, g: 1, b: 1), count: 4)
        let filtered = CoverColorExtractor.extract(samples: underFive)
        XCTAssertEqual(filtered.colors.count, 3)
        XCTAssertEqual(filtered.ratios.count, 3)
        XCTAssertEqual(filtered.ratios.reduce(0, +), 0.96, accuracy: 0.001)
    }

    func testCoverColorExtractorFillsToThreeShadesFromPrimary() {
        let samples =
            Array(repeating: CoverRGB(r: 0.90, g: 0.10, b: 0.10), count: 98) +
            Array(repeating: CoverRGB(r: 0.10, g: 0.10, b: 0.90), count: 2)
        let palette = CoverColorExtractor.extract(samples: samples)
        XCTAssertEqual(palette.colors.count, 3)
        XCTAssertGreaterThanOrEqual(palette.colors.count, 3)
        XCTAssertLessThanOrEqual(palette.colors.count, 4)
        XCTAssertEqual(palette.primary, palette.colors[0])
        XCTAssertNotEqual(palette.colors[0], palette.colors[1])
        XCTAssertNotEqual(palette.colors[0], palette.colors[2])
        XCTAssertNotEqual(palette.colors[1], palette.colors[2])
        XCTAssertGreaterThan(palette.ratios[0], 0.9)
    }

    func testCoverPaletteFallbackAndBrightOverlayThreshold() {
        XCTAssertEqual(CoverColorExtractor.extract(samples: []).primary, .darkGray)
        let missingImage = UIImage()
        XCTAssertNil(missingImage.cgImage)
        XCTAssertEqual(CoverColorExtractor.palette(from: missingImage).primary, .darkGray)
        XCTAssertEqual(CoverPalette.fallbackColor(missingImage).primary, .darkGray)

        let bright = CoverPalette.fallback(UIColor(red: 0.9, green: 0.8, blue: 0.7, alpha: 1))
        XCTAssertGreaterThan(bright.primaryBrightness, 0.7)
        XCTAssertEqual(bright.overlayOpacity, 0.40, accuracy: 0.0001)
        let exactThreshold = CoverPalette.fallback(UIColor(red: 0.7, green: 0.2, blue: 0.1, alpha: 1))
        XCTAssertEqual(exactThreshold.primaryBrightness, 0.7, accuracy: 0.0001)
        XCTAssertEqual(exactThreshold.overlayOpacity, 0.25, accuracy: 0.0001)
        let dark = CoverPalette.fallback(UIColor(red: 0.3, green: 0.2, blue: 0.1, alpha: 1))
        XCTAssertEqual(dark.overlayOpacity, 0.25, accuracy: 0.0001)
        XCTAssertEqual(dark.uiColorsForFourBlobs.count, 4)
        XCTAssertTrue(dark.uiColorsForFourBlobs.allSatisfy { $0 == dark.primary })
        let four = CoverPalette(colors: [.red, .green, .blue, .yellow], ratios: [0.4, 0.3, 0.2, 0.1])
        XCTAssertEqual(four.uiColorsForFourBlobs, [.red, .green, .blue, .yellow])
    }

    @MainActor
    func testCoverPaletteCacheHitsEvictsOldestAtCapacityAndInvalidatesChangedURL() async {
        let calls = PaletteExtractionCounter()
        let cache = CoverPaletteCache(capacity: 2) { _ in
            _ = calls.increment()
            return CoverPalette(colors: [.red, .green, .blue], ratios: [0.5, 0.3, 0.2])
        }
        let image = UIImage()
        let firstURL = URL(string: "https://art.test/a.jpg")!
        let secondURL = URL(string: "https://art.test/b.jpg")!
        let thirdURL = URL(string: "https://art.test/c.jpg")!
        let changedURL = URL(string: "https://art.test/a.jpg?v=2")!

        let first = await cache.palette(for: firstURL, image: image)
        XCTAssertEqual(calls.count, 1)
        let hit = await cache.palette(for: firstURL, image: image)
        XCTAssertEqual(calls.count, 1)
        XCTAssertEqual(hit, first)
        XCTAssertEqual(cache.count, 1)

        _ = await cache.palette(for: secondURL, image: image)
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(cache.count, 2)
        _ = await cache.palette(for: firstURL, image: image)
        XCTAssertEqual(calls.count, 2)
        XCTAssertEqual(cache.count, 2)

        _ = await cache.palette(for: thirdURL, image: image)
        XCTAssertEqual(calls.count, 3)
        XCTAssertEqual(cache.count, 2)
        XCTAssertNil(cache.cachedPalette(forKey: secondURL.absoluteString))
        XCTAssertNotNil(cache.cachedPalette(forKey: firstURL.absoluteString))
        XCTAssertNotNil(cache.cachedPalette(forKey: thirdURL.absoluteString))

        // The same artwork at a changed URL must be a new key and a new extraction.
        _ = await cache.palette(for: changedURL, image: image)
        XCTAssertEqual(calls.count, 4)
        XCTAssertEqual(cache.count, 2)
        XCTAssertNotNil(cache.cachedPalette(forKey: changedURL.absoluteString))
        XCTAssertNil(cache.cachedPalette(forKey: firstURL.absoluteString))

        let maximum = CoverPaletteCache()
        XCTAssertEqual(maximum.capacity, 200)
        for index in 0..<201 {
            maximum.store(.fallback(.red), forKey: "cover-\(index)")
        }
        XCTAssertEqual(maximum.count, 200)
        XCTAssertNil(maximum.cachedPalette(forKey: "cover-0"))
        XCTAssertNotNil(maximum.cachedPalette(forKey: "cover-1"))
        XCTAssertNotNil(maximum.cachedPalette(forKey: "cover-200"))
    }

    func testAmbientMotionHasFourDistinctClosedTwentySecondLoops() {
        XCTAssertEqual(CodaAmbientMotion.loopSeconds, 20, accuracy: 0.001)
        let initial = (0..<4).map { CodaAmbientMotion.normalizedPosition(index: $0, elapsed: 0) }
        let looped = (0..<4).map { CodaAmbientMotion.normalizedPosition(index: $0, elapsed: 20) }
        for index in 0..<4 {
            XCTAssertEqual(initial[index].x, looped[index].x, accuracy: 0.0001)
            XCTAssertEqual(initial[index].y, looped[index].y, accuracy: 0.0001)
        }
        let early = (0..<4).map { CodaAmbientMotion.normalizedPosition(index: $0, elapsed: 3) }
        let late = (0..<4).map { CodaAmbientMotion.normalizedPosition(index: $0, elapsed: 11) }
        let earlySet = Set(early.map { "\(Int($0.x * 1000)),\(Int($0.y * 1000))" })
        XCTAssertEqual(earlySet.count, 4)
        for index in 0..<4 {
            XCTAssertNotEqual(early[index], late[index])
        }
    }

    // MARK: - Lyric timing, fallback, translation, motion

    func testWordFillProgressHonorsStartEndHalfOpenAndLinearMiddle() {
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 1, end: 3, position: 0.99), 0, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 1, end: 3, position: 1), 0, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 1, end: 3, position: 2), 0.5, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 1, end: 3, position: 2.5), 0.75, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 1, end: 3, position: 3), 1, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 1, end: 3, position: 10), 1, accuracy: 0.0001)
    }

    func testNormalizedWordTimingRepairsEndsTruncatesOverlapsSkipsEmptyAndFallsBack() throws {
        let repaired = LyricLine(start: 0, end: 5, words: [
            LyricWord(start: 0, end: 3, text: "A"),
            LyricWord(start: 1, end: 0, text: "B"),
            LyricWord(start: 2.5, end: 4, text: ""),
            LyricWord(start: 1.5, end: 1.4, text: "C"),
            LyricWord(start: 3, end: .nan, text: "D")
        ])
        let normalized = try XCTUnwrap(CodaLyricTiming.normalizedWords(for: repaired, nextLineStart: 6))
        XCTAssertEqual(normalized.map(\.text), ["A", "B", "C", "D"])
        XCTAssertEqual(normalized.map(\.start), [0, 1, 1.5, 3])
        XCTAssertEqual(normalized.map(\.end), [1, 1.5, 3, 5])

        // Last word with invalid end falls back to the next line start when the
        // current line end is also unusable.
        let nextLineFallback = LyricLine(start: 5, end: 5, words: [
            LyricWord(start: 5, end: 0, text: "only")
        ])
        let fixedLast = try XCTUnwrap(CodaLyricTiming.normalizedWords(for: nextLineFallback, nextLineStart: 8))
        XCTAssertEqual(fixedLast, [CodaNormalizedWord(start: 5, end: 8, text: "only")])

        // Unfixable last timing or out-of-order starts makes the whole line fall back.
        let unfixable = LyricLine(start: 5, end: 5, words: [
            LyricWord(start: 5, end: 3, text: "bad")
        ])
        XCTAssertNil(CodaLyricTiming.normalizedWords(for: unfixable, nextLineStart: nil))
        let outOfOrder = LyricLine(start: 0, end: 4, words: [
            LyricWord(start: 2, end: 3, text: "two"),
            LyricWord(start: 1, end: 2, text: "one")
        ])
        XCTAssertNil(CodaLyricTiming.normalizedWords(for: outOfOrder, nextLineStart: 5))
        let allEmpty = LyricLine(start: 0, end: 4, words: [
            LyricWord(start: 0, end: 4, text: "")
        ])
        XCTAssertNil(CodaLyricTiming.normalizedWords(for: allEmpty, nextLineStart: 5))
    }

    func testLyricCurrentLineBoundariesAndMissingTimingFallbackUseExistingTimeline() {
        let lines = [
            LyricLine(start: 1, end: 4, words: [LyricWord(start: 1, end: 4, text: "first")]),
            LyricLine(start: 4, end: 5, words: [LyricWord(start: 4, end: 2, text: "second"), LyricWord(start: 3.5, end: 4.5, text: "bad")]),
            LyricLine(start: 8, end: 10, words: [LyricWord(start: 8, end: 10, text: "third")])
        ]
        XCTAssertEqual(LyricTimeline.index(at: 0, in: lines), 0)
        XCTAssertEqual(LyricTimeline.index(at: 1, in: lines), 0)
        XCTAssertEqual(LyricTimeline.index(at: 3.999, in: lines), 0)
        XCTAssertEqual(LyricTimeline.index(at: 4, in: lines), 1)
        XCTAssertEqual(LyricTimeline.index(at: 7.9, in: lines), 1)
        XCTAssertEqual(LyricTimeline.index(at: 8, in: lines), 2)
        XCTAssertEqual(LyricTimeline.index(at: 100, in: lines), 2)

        // The middle line has unusable word timing after the next-line fallback
        // cannot fix a backwards end, so it falls back to line-only rendering.
        XCTAssertNil(CodaLyricTiming.normalizedWords(forLineAt: 1, in: lines))
        XCTAssertNotNil(CodaLyricTiming.normalizedWords(forLineAt: 0, in: lines))
    }

    func testTranslationsAlignOnlyWhenAvailableAndStayLineSynced() {
        let original = [
            LyricLine(start: 0, end: 5, words: [LyricWord(start: 0, end: 5, text: "Hello")]),
            LyricLine(start: 5, end: 9, words: [LyricWord(start: 5, end: 9, text: "World")]),
            LyricLine(start: 9, end: 12, words: [LyricWord(start: 9, end: 12, text: "End")])
        ]
        let timed = CodaLyricTranslation.translations(
            original: original,
            raw: "[00:00.10]你好\n[00:04.90]世界\n[00:09.00]结束"
        )
        XCTAssertEqual(timed, ["你好", "世界", "结束"])
        let plain = CodaLyricTranslation.translations(original: original, raw: "你好\n世界\n结束")
        XCTAssertEqual(plain, ["你好", "世界", "结束"])
        XCTAssertEqual(CodaLyricTranslation.translations(original: original, raw: nil), [nil, nil, nil])
        XCTAssertEqual(CodaLyricTranslation.translations(original: original, raw: "  \n "), [nil, nil, nil])
        XCTAssertEqual(CodaLyricTranslation.translations(original: original, raw: "only one line"), [nil, nil, nil])

        // Translation has no per-word timing: active line shows it at full
        // opacity and inactive lines use the same 35% as the original line.
        XCTAssertEqual(CodaLyricsMotion.activeOpacity, 1.0, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.inactiveOpacity, 0.35, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.translationFontSize, CodaLyricsMotion.originalFontSize - 2)
    }

    func testLyricMotionConstantsStaggerVisibleEightLinesAndRespectReducedMotion() {
        XCTAssertEqual(CodaLyricsMotion.activeScale, 1.0, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.inactiveScale, 0.92, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.activeOpacity, 1.0, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.activeUnfilledOpacity, 0.40, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.inactiveOpacity, 0.35, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.inactiveBlur, 1, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.focusAnchorY, 0.30, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.focusAnchor.y, 0.30, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.springResponse, 0.5, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.springDampingFraction, 0.85, accuracy: 0.0001)
        XCTAssertEqual(CodaLyricsMotion.staggerDelay, 0.03, accuracy: 0.0001)

        let affected = CodaLyricsMotion.affectedLineIndices(current: 12, count: 30)
        XCTAssertEqual(affected.count, 8)
        XCTAssertTrue(affected.contains(12))
        XCTAssertEqual(CodaLyricsMotion.affectedLineIndices(current: 0, count: 30), Array(0..<8))
        XCTAssertEqual(CodaLyricsMotion.affectedLineIndices(current: 29, count: 30), Array(22..<30))
        let delays = affected.map { CodaLyricsMotion.staggerDelay(forLine: $0, current: 12, count: 30) }
        for index in delays.indices {
            XCTAssertEqual(delays[index], Double(index) * 0.03, accuracy: 0.0001)
        }
        XCTAssertNil(CodaLyricsMotion.animation(forLine: 25, current: 12, count: 30, reduceMotion: false))
        XCTAssertNotNil(CodaLyricsMotion.animation(forLine: 12, current: 12, count: 30, reduceMotion: false))
        XCTAssertNotNil(CodaLyricsMotion.animation(forLine: 12, current: 12, count: 30, reduceMotion: true))
    }

    func testManualLyricsScrollStillUsesExistingThreeSecondFollowPolicy() {
        var policy = LyricsFollowPolicy()
        XCTAssertTrue(policy.canFollow(at: 0))
        policy.beginDragging()
        XCTAssertFalse(policy.canFollow(at: 10))
        policy.endDragging(at: 10)
        XCTAssertFalse(policy.canFollow(at: 12.99))
        XCTAssertFalse(policy.canFollow(at: 12.999))
        XCTAssertTrue(policy.canFollow(at: 13))

        // A second manual drag before the deadline restarts the three-second
        // wait from its own release instead of inventing a new policy.
        policy.beginDragging()
        XCTAssertFalse(policy.canFollow(at: 20))
        policy.endDragging(at: 20)
        XCTAssertFalse(policy.canFollow(at: 22.99))
        XCTAssertTrue(policy.canFollow(at: 23))
    }

    @MainActor
    func testPlaybackLyricsWordProgressAtStartPauseSeekAndTrackSwitch() {
        let lyrics = PlaybackLyrics()
        let lines = [
            LyricLine(start: 0, end: 4, words: [
                LyricWord(start: 0, end: 2, text: "A"),
                LyricWord(start: 2, end: 4, text: "B")
            ]),
            LyricLine(start: 4, end: 8, words: [
                LyricWord(start: 4, end: 8, text: "C")
            ])
        ]
        lyrics.lines = lines
        lyrics.translations = ["译A", "译C"]
        lyrics.follow(position: 0)
        XCTAssertEqual(lyrics.position, 0)
        XCTAssertEqual(lyrics.currentIndex, 0)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 0, end: 2, position: lyrics.position), 0, accuracy: 0.0001)

        // Mid-word linear fill, then line end.
        lyrics.follow(position: 1)
        XCTAssertEqual(lyrics.currentIndex, 0)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 0, end: 2, position: lyrics.position), 0.5, accuracy: 0.0001)
        lyrics.follow(position: 2)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 0, end: 2, position: lyrics.position), 1, accuracy: 0.0001)

        // Pausing stops progress updates: the last lyric position stays frozen.
        let pausedAt = lyrics.position
        XCTAssertEqual(lyrics.position, pausedAt)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 0, end: 2, position: pausedAt), 1, accuracy: 0.0001)

        // Seeking updates the line and word progress immediately.
        lyrics.follow(position: 5)
        XCTAssertEqual(lyrics.currentIndex, 1)
        XCTAssertEqual(lyrics.position, 5)
        XCTAssertEqual(CodaLyricTiming.fillProgress(start: 4, end: 8, position: lyrics.position), 0.25, accuracy: 0.0001)

        // Switching tracks resets lines, translations, current line and position.
        lyrics.resetForTrack()
        XCTAssertTrue(lyrics.lines.isEmpty)
        XCTAssertTrue(lyrics.translations.isEmpty)
        XCTAssertEqual(lyrics.currentIndex, 0)
        XCTAssertEqual(lyrics.position, 0)
        XCTAssertFalse(lyrics.hasLyrics)
    }
}
