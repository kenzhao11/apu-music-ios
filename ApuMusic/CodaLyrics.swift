import SwiftUI

struct CodaNormalizedWord: Equatable {
    let start: Double
    var end: Double
    let text: String
}

enum CodaLyricTiming {
    /// Normalizes one timed line for word-by-word fill:
    /// - empty words are skipped
    /// - missing/invalid end takes the next word's start, or line end / next line start
    /// - overlapping previous words are truncated in order at the next word's start
    /// - any unfixable timing returns nil, so the whole line falls back to line display
    static func normalizedWords(for line: LyricLine, nextLineStart: Double?) -> [CodaNormalizedWord]? {
        let words = line.words.filter { !$0.text.isEmpty }
        guard !words.isEmpty else { return nil }
        var result: [CodaNormalizedWord] = []
        result.reserveCapacity(words.count)

        for (index, word) in words.enumerated() {
            guard word.start.isFinite else { return nil }
            if let previous = result.last, word.start < previous.start { return nil }
            var end = word.end
            let needsRepair = !end.isFinite || end <= word.start
            if needsRepair {
                if index + 1 < words.count {
                    let nextStart = words[index + 1].start
                    guard nextStart.isFinite, nextStart > word.start else { return nil }
                    end = nextStart
                } else if line.end.isFinite, line.end > word.start {
                    end = line.end
                } else if let nextLineStart, nextLineStart.isFinite, nextLineStart > word.start {
                    end = nextLineStart
                } else {
                    return nil
                }
            }
            result.append(CodaNormalizedWord(start: word.start, end: end, text: word.text))
        }

        // Truncate overlap in order: an earlier word ends where the next starts.
        if result.count > 1 {
            for index in 0..<(result.count - 1) {
                let nextStart = result[index + 1].start
                if result[index].end > nextStart {
                    result[index].end = nextStart
                }
            }
        }
        guard result.allSatisfy({ $0.start.isFinite && $0.end.isFinite && $0.end > $0.start }) else {
            return nil
        }
        return result
    }

    static func normalizedWords(forLineAt index: Int, in lines: [LyricLine]) -> [CodaNormalizedWord]? {
        guard lines.indices.contains(index) else { return nil }
        let nextStart = lines.indices.contains(index + 1) ? lines[index + 1].start : nil
        return normalizedWords(for: lines[index], nextLineStart: nextStart)
    }

    /// Half-open [start, end): before start is 0, at/after end is 1, inside
    /// is a linear fill fraction.
    static func fillProgress(start: Double, end: Double, position: Double) -> Double {
        guard position.isFinite, start.isFinite, end.isFinite, end > start else { return 0 }
        if position < start { return 0 }
        if position >= end { return 1 }
        return min(max((position - start) / (end - start), 0), 1)
    }
}

enum CodaLyricTranslation {
    /// Uses the existing Models.swift line parser for the side-track LRC and
    /// attaches the nearest unused translation line to each original line.
    static func translations(original: [LyricLine], raw: String?) -> [String?] {
        let empty = [String?](repeating: nil, count: original.count)
        guard !original.isEmpty,
              let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return empty }

        let parsed = Lyrics(available: true, plain: raw, translation: nil, words: nil).timedLines
        if !parsed.isEmpty {
            var used = Set<Int>()
            var result = empty
            for (lineIndex, originalLine) in original.enumerated() {
                var bestIndex: Int?
                var bestDistance = Double.greatestFiniteMagnitude
                for (translationIndex, translatedLine) in parsed.enumerated() where !used.contains(translationIndex) {
                    let text = translatedLine.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    let distance = abs(translatedLine.start - originalLine.start)
                    if distance < bestDistance {
                        bestDistance = distance
                        bestIndex = translationIndex
                    }
                }
                if let bestIndex {
                    used.insert(bestIndex)
                    let text = parsed[bestIndex].text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !text.isEmpty { result[lineIndex] = text }
                }
            }
            return result
        }

        // Some upstream payloads provide untimed plain translation lines in
        // the same order as the original lines.
        let plainLines = raw.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard plainLines.count == original.count else { return empty }
        return plainLines.map { Optional($0) }
    }
}

enum CodaLyricsMotion {
    static let activeScale: CGFloat = 1.0
    static let inactiveScale: CGFloat = 0.92
    static let activeOpacity: Double = 1.0
    static let activeUnfilledOpacity: Double = 0.40
    static let inactiveOpacity: Double = 0.35
    static let inactiveBlur: CGFloat = 1
    static let focusAnchor = UnitPoint(x: 0.5, y: 0.30)
    static let focusAnchorY: CGFloat = 0.30
    static let springResponse: Double = 0.5
    static let springDampingFraction: Double = 0.85
    static let staggerDelay: Double = 0.03
    static let maxStaggerLines: Int = 8
    static let originalFontSize: CGFloat = 17
    static let translationFontSize: CGFloat = 15

    static func affectedLineIndices(current: Int, count: Int) -> [Int] {
        guard count > 0 else { return [] }
        let current = min(max(0, current), count - 1)
        let windowSize = min(maxStaggerLines, count)
        let leading = min(3, windowSize - 1)
        var lower = current - leading
        lower = max(0, min(lower, count - windowSize))
        return Array(lower..<(lower + windowSize))
    }

    static func staggerDelay(forLine index: Int, current: Int, count: Int) -> Double {
        let indices = affectedLineIndices(current: current, count: count)
        guard let order = indices.firstIndex(of: index) else { return 0 }
        return Double(order) * staggerDelay
    }

    static func animation(forLine index: Int, current: Int, count: Int, reduceMotion: Bool) -> Animation? {
        let indices = affectedLineIndices(current: current, count: count)
        guard indices.contains(index) else { return nil }
        if reduceMotion {
            return .easeInOut(duration: 0.2)
        }
        let delay = Double(max(0, indices.firstIndex(of: index) ?? 0)) * staggerDelay
        return .spring(response: springResponse, dampingFraction: springDampingFraction).delay(delay)
    }
}

struct CodaLyricsScrollBounceModifier: ViewModifier {
    let reduceMotion: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceMotion {
            if #available(iOS 16.4, *) {
                content.scrollBounceBehavior(.basedOnSize, axes: .vertical)
            } else {
                content
            }
        } else {
            content
        }
    }
}

struct CodaLyricWordsLayout: Layout {
    var spacing: CGFloat = 0
    var horizontalAlignment: HorizontalAlignment = .leading

    private func makeRows(width: CGFloat, subviews: Subviews) -> [(Range<Int>, CGFloat, CGFloat)] {
        var rows: [(Range<Int>, CGFloat, CGFloat)] = []
        var start = 0
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            if index > start, rowWidth + spacing + size.width > width + 0.5 {
                rows.append((start..<index, rowWidth, rowHeight))
                start = index
                rowWidth = 0
                rowHeight = 0
            }
            rowWidth += (index == start ? 0 : spacing) + size.width
            rowHeight = max(rowHeight, size.height)
        }
        if start < subviews.count { rows.append((start..<subviews.count, rowWidth, rowHeight)) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard !subviews.isEmpty else { return .zero }
        let maxWidth = proposal.width ?? subviews.reduce(CGFloat.zero) { $0 + $1.sizeThatFits(.unspecified).width }
        let rows = makeRows(width: maxWidth, subviews: subviews)
        return CGSize(width: horizontalAlignment == .center ? maxWidth : min(maxWidth, rows.map { $0.1 }.max() ?? 0),
                      height: rows.reduce(CGFloat.zero) { $0 + $1.2 })
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = makeRows(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (range, rowWidth, rowHeight) in rows {
            var x = horizontalAlignment == .center
                ? bounds.minX + max(0, (bounds.width - rowWidth) / 2)
                : bounds.minX
            for index in range {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += rowHeight
        }
    }
}

struct CodaWordFillText: View {
    let text: String
    let progress: Double
    let active: Bool
    let reduceMotion: Bool

    var body: some View {
        Text(text)
            .foregroundStyle(Color.white.opacity(active ? CodaLyricsMotion.activeUnfilledOpacity : CodaLyricsMotion.inactiveOpacity))
            .overlay {
                GeometryReader { proxy in
                    Text(text)
                        .foregroundStyle(Color.white.opacity(active ? CodaLyricsMotion.activeOpacity : CodaLyricsMotion.inactiveOpacity))
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                        .mask(alignment: .leading) {
                            Rectangle()
                                .frame(width: proxy.size.width * CGFloat(min(max(progress, 0), 1)),
                                       height: proxy.size.height)
                                .animation(reduceMotion ? nil : .linear(duration: 0.2), value: progress)
                        }
                }
                .allowsHitTesting(false)
            }
            .fixedSize()
    }
}

struct CodaLyricLineView: View {
    let line: LyricLine
    let translation: String?
    let active: Bool
    let position: Double
    let normalizedWords: [CodaNormalizedWord]?
    let reduceMotion: Bool
    let animation: Animation?
    let animationKey: Int

    var body: some View {
        VStack(spacing: 4) {
            originalText
            if let translation, !translation.isEmpty {
                Text(translation)
                    .font(.system(size: CodaLyricsMotion.translationFontSize, weight: active ? .medium : .regular))
                    .foregroundStyle(Color.white.opacity(active ? CodaLyricsMotion.activeOpacity : CodaLyricsMotion.inactiveOpacity))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .scaleEffect(active ? CodaLyricsMotion.activeScale : CodaLyricsMotion.inactiveScale)
        .blur(radius: (!active && !reduceMotion) ? CodaLyricsMotion.inactiveBlur : 0)
        .frame(maxWidth: .infinity)
        .animation(animation, value: animationKey)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.text.isEmpty ? "♪" : line.text)
        .accessibilityIdentifier(active ? "当前歌词行" : "歌词行-\(Int(line.start * 1000))")
        .accessibilityValue(String(format: "%.2f", CodaLyricTiming.fillProgress(start: line.start, end: line.end, position: position)))
        .task(id: "\(active)-\(normalizedWords?.count ?? -1)") {
            guard active else { return }
            CodaLog.logger.notice("lyrics active line=\(line.start, privacy: .public) normalizedWords=\(normalizedWords?.count ?? -1, privacy: .public)")
        }
    }

    @ViewBuilder
    private var originalText: some View {
        if active, let normalizedWords, !normalizedWords.isEmpty {
            CodaLyricWordsLayout(spacing: 0) {
                ForEach(Array(normalizedWords.enumerated()), id: \.offset) { _, word in
                    CodaWordFillText(
                        text: word.text,
                        progress: CodaLyricTiming.fillProgress(start: word.start, end: word.end, position: position),
                        active: active,
                        reduceMotion: reduceMotion
                    )
                    .font(.system(size: CodaLyricsMotion.originalFontSize, weight: .semibold))
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        } else {
            Text(line.text.isEmpty ? "♪" : line.text)
                .font(.system(size: CodaLyricsMotion.originalFontSize, weight: active ? .semibold : .regular))
                .foregroundStyle(Color.white.opacity(active ? CodaLyricsMotion.activeOpacity : CodaLyricsMotion.inactiveOpacity))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
        }
    }
}
