import Combine
import QuartzCore
import SwiftUI
import UIKit

struct CodaKaraokeGlyph: Identifiable {
    let id: Int
    let text: String
    let start: Double
    let end: Double
}

struct CodaKaraokeSegments {
    enum Mode: String {
        case word = "word"
        case lineLevel = "line-level"
        case fallback = "fallback"
    }

    let mode: Mode
    let glyphs: [CodaKaraokeGlyph]
    let normalizedWordCount: Int
    let reason: String
}

enum CodaKaraokeStyle {
    static let activeOpacity: Double = 0.76
    static let inactiveOpacity: Double = 0.25
    static let inactiveScale: CGFloat = 0.98
    static let focusAnchor = UnitPoint(x: 0.5, y: 0.30)
    static let focusAnchorY: CGFloat = 0.30
    static let maxBlur: CGFloat = 4.0
    static let fontBelowDistance: Int = 6
    static let minimumInactiveOpacity: Double = 0.10
    static let springResponse: Double = 0.5
    static let springDampingFraction: Double = 0.85
    static let staggerDelay: Double = 0.03
    static let fontSize: CGFloat = 18
    static let translationFontSize: CGFloat = 15
    static let lineAlignment: HorizontalAlignment = .center
    static let textAlignment: TextAlignment = .center
    static let scaleAnchor: UnitPoint = .center

    static func centeredRowOrigins(widths: [CGFloat], containerWidth: CGFloat) -> [CGFloat] {
        guard !widths.isEmpty else { return [] }
        var origins = Array(repeating: CGFloat.zero, count: widths.count)
        var start = 0
        var rowWidth: CGFloat = 0
        func flush(_ end: Int) {
            guard end > start else { return }
            var x = max(0, (containerWidth - rowWidth) / 2)
            for i in start..<end {
                origins[i] = x
                x += widths[i]
            }
            start = end
            rowWidth = 0
        }
        for i in widths.indices {
            if i > start, rowWidth + widths[i] > containerWidth + 0.5 { flush(i) }
            rowWidth += widths[i]
        }
        flush(widths.count)
        return origins
    }

    static func inactiveOpacity(distance: Int) -> Double {
        let d = max(1, distance)
        if d >= fontBelowDistance { return minimumInactiveOpacity }
        return max(minimumInactiveOpacity, inactiveOpacity - 0.025 * Double(d - 1))
    }

    static func inactiveBlur(distance: Int) -> CGFloat {
        let d = max(1, distance)
        if d >= fontBelowDistance { return maxBlur }
        return min(maxBlur, 0.6 * CGFloat(d - 1))
    }

    static func lineDelay(distance: Int) -> Double {
        // 0.025–0.05s per line, capped at the farthest visible line.
        let d = min(max(0, distance), 2)
        return staggerDelay + Double(d) * 0.005
    }

    static func lineAnimation(distance: Int, reduceMotion: Bool) -> Animation? {
        if reduceMotion { return .easeInOut(duration: 0.18) }
        return .spring(response: springResponse, dampingFraction: springDampingFraction)
            .delay(lineDelay(distance: min(distance, 2)))
    }

    static func easedFill(rawProgress: Double, duration: Double) -> Double {
        guard rawProgress.isFinite, rawProgress > 0 else { return 0 }
        if rawProgress >= 1 { return 1 }
        let exponent = duration >= 0.8 ? 2.2 : 1.35
        return 1 - pow(1 - rawProgress, exponent)
    }

    static func maskStops(progress: Double, band: Double = 0.12) -> [Gradient.Stop] {
        let p = min(max(progress, 0), 1)
        if p <= 0 {
            return [.init(color: Color.white.opacity(0), location: 0),
                    .init(color: Color.white.opacity(0), location: 1)]
        }
        if p >= 1 {
            return [.init(color: .white, location: 0), .init(color: .white, location: 1)]
        }
        let lead = max(0, p - band)
        let trail = min(1, p + band)
        var stops: [Gradient.Stop] = [.init(color: .white, location: 0)]
        if lead > 0.0001 {
            stops.append(.init(color: .white, location: lead))
        }
        if trail < 0.9999 {
            stops.append(.init(color: Color.white.opacity(0), location: trail))
            stops.append(.init(color: Color.white.opacity(0), location: 1))
        } else {
            stops.append(.init(color: Color.white.opacity(0), location: 1))
        }
        return stops
    }
}

enum CodaKaraokeTiming {
    static func segments(forLineAt index: Int, in lines: [LyricLine]) -> CodaKaraokeSegments {
        guard lines.indices.contains(index) else {
            return CodaKaraokeSegments(mode: .fallback, glyphs: [], normalizedWordCount: 0, reason: "no-line")
        }
        let line = lines[index]
        let nextStart = lines.indices.contains(index + 1) ? lines[index + 1].start : nil
        let nonEmptyWords = line.words.filter { !$0.text.isEmpty }
        let normalized = CodaLyricTiming.normalizedWords(for: line, nextLineStart: nextStart)
        if let normalized, !normalized.isEmpty {
            let mode: CodaKaraokeSegments.Mode = nonEmptyWords.count > 1 ? .word : .lineLevel
            let glyphs = glyphs(from: normalized)
            return CodaKaraokeSegments(
                mode: mode,
                glyphs: glyphs,
                normalizedWordCount: normalized.count,
                reason: mode == .word ? "word-timed" : "line-timed-word"
            )
        }
        // Existing normalized timing could not repair the whole line: still
        // render line-level evenly spaced fill when the line itself is timed.
        let text = line.text.isEmpty ? "♪" : line.text
        if line.start.isFinite, line.end.isFinite, line.end > line.start, !text.isEmpty {
            let chars = Array(text)
            let step = (line.end - line.start) / Double(max(1, chars.count))
            let glyphs = chars.enumerated().map { offset, char in
                CodaKaraokeGlyph(
                    id: offset,
                    text: String(char),
                    start: line.start + Double(offset) * step,
                    end: line.start + Double(offset + 1) * step
                )
            }
            return CodaKaraokeSegments(
                mode: .lineLevel,
                glyphs: glyphs,
                normalizedWordCount: normalized?.count ?? 0,
                reason: "normalized-nil-line-fallback"
            )
        }
        return CodaKaraokeSegments(mode: .fallback, glyphs: [], normalizedWordCount: normalized?.count ?? 0,
                                   reason: "unusable-line-timing")
    }

    private static func glyphs(from words: [CodaNormalizedWord]) -> [CodaKaraokeGlyph] {
        var result: [CodaKaraokeGlyph] = []
        for word in words {
            let chars = Array(word.text)
            guard !chars.isEmpty else { continue }
            let duration = max(0, word.end - word.start)
            let step = duration / Double(chars.count)
            for (offset, char) in chars.enumerated() {
                let start = word.start + Double(offset) * step
                let end = word.start + Double(offset + 1) * step
                result.append(CodaKaraokeGlyph(id: result.count, text: String(char), start: start, end: end))
            }
        }
        return result
    }

    static func progress(for glyph: CodaKaraokeGlyph, position: Double) -> Double {
        guard glyph.end > glyph.start else { return position >= glyph.end ? 1 : 0 }
        let raw = (position - glyph.start) / (glyph.end - glyph.start)
        return CodaKaraokeStyle.easedFill(rawProgress: raw, duration: glyph.end - glyph.start)
    }

    static func lineProgress(for line: LyricLine, position: Double) -> Double {
        guard line.end > line.start else { return 0 }
        let raw = (position - line.start) / (line.end - line.start)
        return min(max(raw, 0), 1)
    }
}

final class CodaDisplayLinkProxy: NSObject {
    weak var owner: CodaKaraokeClock?
    @objc func tick() {
        owner?.tick()
    }
}

final class CodaKaraokeClock: ObservableObject {
    @Published private(set) var position: Double = 0
    private var displayLink: CADisplayLink?
    private var proxy: CodaDisplayLinkProxy?
    private var provider: (() -> Double)?

    func start(provider: @escaping () -> Double) {
        self.provider = provider
        sync(to: max(0, provider()))
        guard displayLink == nil else {
            displayLink?.isPaused = false
            return
        }
        let proxy = CodaDisplayLinkProxy()
        proxy.owner = self
        self.proxy = proxy
        let link = CADisplayLink(target: proxy, selector: #selector(CodaDisplayLinkProxy.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 60)
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        proxy = nil
        provider = nil
    }

    func sync(to value: Double) {
        let safe = value.isFinite ? max(0, value) : 0
        if abs(safe - position) > 0.0005 { position = safe }
    }

    func tick() {
        guard let provider else { return }
        let value = provider()
        guard value.isFinite else { return }
        sync(to: value)
    }

    deinit {
        displayLink?.invalidate()
    }
}

struct CodaKaraokeGlyphView: View {
    let glyph: CodaKaraokeGlyph
    let position: Double

    private var progress: Double {
        CodaKaraokeTiming.progress(for: glyph, position: position)
    }

    var body: some View {
        let filled = progress
        return Text(glyph.text)
            .font(.system(size: CodaKaraokeStyle.fontSize, weight: .semibold))
            .foregroundStyle(Color.white.opacity(CodaKaraokeStyle.activeOpacity))
            .overlay {
                GeometryReader { proxy in
                    Text(glyph.text)
                        .font(.system(size: CodaKaraokeStyle.fontSize, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                        .mask(
                            LinearGradient(
                                stops: CodaKaraokeStyle.maskStops(progress: filled),
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .shadow(color: Color.white.opacity(0.38 * filled), radius: 4)
                }
                .allowsHitTesting(false)
            }
            .offset(y: CGFloat(-1.2 * filled))
            .fixedSize()
    }
}

struct CodaKaraokeActiveLineView: View {
    @ObservedObject var clock: CodaKaraokeClock
    let line: LyricLine
    let segments: CodaKaraokeSegments
    let reduceMotion: Bool

    var body: some View {
        CodaLyricWordsLayout(spacing: 0, horizontalAlignment: .center) {
            ForEach(segments.glyphs) { glyph in
                CodaKaraokeGlyphView(glyph: glyph, position: clock.position)
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.text.isEmpty ? "♪" : line.text)
        .accessibilityIdentifier("当前歌词行")
        .accessibilityValue(String(format: "%.2f", CodaKaraokeTiming.lineProgress(for: line, position: clock.position)))
        .task(id: "\(segments.mode.rawValue)-\(segments.glyphs.count)-\(segments.normalizedWordCount)") {
            CodaLog.logger.notice(
                "lyrics active line=\(line.start, privacy: .public) mode=\(segments.mode.rawValue, privacy: .public) glyphs=\(segments.glyphs.count, privacy: .public) normalizedWords=\(segments.normalizedWordCount, privacy: .public) reason=\(segments.reason, privacy: .public)"
            )
        }
    }
}

struct CodaKaraokeLineView: View {
    let clock: CodaKaraokeClock
    let index: Int
    let line: LyricLine
    let translation: String?
    let active: Bool
    let distance: Int
    let segments: CodaKaraokeSegments
    let reduceMotion: Bool
    let animationKey: Int

    var body: some View {
        VStack(alignment: CodaKaraokeStyle.lineAlignment, spacing: 4) {
            if active {
                if segments.glyphs.isEmpty {
                    Text(line.text.isEmpty ? "♪" : line.text)
                        .font(.system(size: CodaKaraokeStyle.fontSize, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(CodaKaraokeStyle.activeOpacity))
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(CodaKaraokeStyle.textAlignment)
                        .accessibilityIdentifier("当前歌词行")
                        .accessibilityValue("0.00")
                } else {
                    CodaKaraokeActiveLineView(clock: clock, line: line, segments: segments, reduceMotion: reduceMotion)
                }
            } else {
                Text(line.text.isEmpty ? "♪" : line.text)
                    .font(.system(size: CodaKaraokeStyle.fontSize, weight: .regular))
                    .foregroundStyle(Color.white.opacity(CodaKaraokeStyle.inactiveOpacity(distance: distance)))
                    .multilineTextAlignment(CodaKaraokeStyle.textAlignment)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(line.text.isEmpty ? "♪" : line.text)
                    .accessibilityIdentifier("歌词行-\(index)")
            }
            if let translation, !translation.isEmpty {
                Text(translation)
                    .font(.system(size: CodaKaraokeStyle.translationFontSize,
                                  weight: active ? .medium : .regular))
                    .foregroundStyle(Color.white.opacity(active ? CodaKaraokeStyle.activeOpacity
                                                               : CodaKaraokeStyle.inactiveOpacity(distance: distance)))
                    .multilineTextAlignment(CodaKaraokeStyle.textAlignment)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .blur(radius: active ? 0 : CodaKaraokeStyle.inactiveBlur(distance: distance))
            }
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .scaleEffect(active ? 1 : CodaKaraokeStyle.inactiveScale, anchor: CodaKaraokeStyle.scaleAnchor)
        .blur(radius: active ? 0 : CodaKaraokeStyle.inactiveBlur(distance: distance))
        .animation(CodaKaraokeStyle.lineAnimation(distance: distance, reduceMotion: reduceMotion), value: animationKey)
    }
}
