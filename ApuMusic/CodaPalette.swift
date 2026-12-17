import UIKit

struct CoverPalette: Equatable {
    let colors: [UIColor]
    let ratios: [Double]

    var primary: UIColor { colors.first ?? .darkGray }
    var primaryBrightness: Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard primary.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return 0 }
        return Double(max(red, max(green, blue)))
    }

    /// A bright primary artwork color needs the stronger black veil so
    /// white lyrics remain readable over the ambient background.
    var overlayOpacity: Double {
        primaryBrightness > 0.7 ? 0.40 : 0.25
    }

    static func fallback(_ color: UIColor) -> CoverPalette {
        CoverPalette(colors: [color], ratios: [1])
    }

    static func fallbackColor(_ image: UIImage) -> CoverPalette {
        .fallback(Build11Policy.coverColor(image))
    }

    var uiColorsForFourBlobs: [UIColor] {
        guard !colors.isEmpty else { return Array(repeating: .darkGray, count: 4) }
        return (0..<4).map { colors[$0 % colors.count] }
    }
}

struct CoverRGB: Equatable {
    var r: Double
    var g: Double
    var b: Double

    var red: CGFloat { CGFloat(r) }
    var green: CGFloat { CGFloat(g) }
    var blue: CGFloat { CGFloat(b) }
    var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
    var packed: Int { (Int((r * 255).rounded()) << 16) | (Int((g * 255).rounded()) << 8) | Int((b * 255).rounded()) }

    var uiColor: UIColor {
        UIColor(red: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1)
    }
}

/// A small, deterministic four-center k-means implementation. It works from
/// downscaled cover pixels on a background task; no third-party code is used.
enum CoverColorExtractor {
    static let defaultColorCount = 4
    static let minimumRatio = 0.05

    private struct Cluster {
        var sum: CoverRGB
        var count: Int
        var mean: CoverRGB {
            guard count > 0 else { return sum }
            let divisor = Double(count)
            return CoverRGB(r: sum.r / divisor, g: sum.g / divisor, b: sum.b / divisor)
        }
    }

    static func palette(from image: UIImage) -> CoverPalette {
        guard let cgImage = image.cgImage else {
            CodaLog.logger.notice("palette extractor failed reason=missingCGImage")
            return .fallback(.darkGray)
        }
        let side = 64
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        let rendered = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard rendered else {
            CodaLog.logger.notice("palette extractor failed reason=contextRender")
            return .fallback(.darkGray)
        }

        var samples: [CoverRGB] = []
        samples.reserveCapacity(side * side)
        for offset in stride(from: 0, to: bytes.count, by: 4) {
            let alpha = bytes[offset + 3]
            guard alpha >= 16 else { continue }
            let scale = 255.0 / Double(alpha)
            let red = min(255.0, Double(bytes[offset]) * scale) / 255.0
            let green = min(255.0, Double(bytes[offset + 1]) * scale) / 255.0
            let blue = min(255.0, Double(bytes[offset + 2]) * scale) / 255.0
            samples.append(CoverRGB(r: red, g: green, b: blue))
        }
        guard !samples.isEmpty else {
            CodaLog.logger.notice("palette extractor failed reason=emptySamples")
            return .fallback(.darkGray)
        }
        return extract(samples: samples)
    }

    static func extract(samples: [CoverRGB], colorCount: Int = defaultColorCount) -> CoverPalette {
        guard !samples.isEmpty else { return .fallback(.darkGray) }
        let k = min(max(1, colorCount), defaultColorCount)
        // Deterministic farthest-first seeds avoid random color jitter, keep
        // equal-area colors separate, and still find a small distinct accent.
        var centers: [CoverRGB] = [samples[0]]
        while centers.count < k {
            var candidate: CoverRGB?
            var bestDistance = -1.0
            for sample in samples {
                let distance = centers.map { colorDistance(sample, $0) }.min() ?? 0
                if distance > bestDistance + 1e-12
                    || (abs(distance - bestDistance) <= 1e-12 && (candidate == nil || sample.packed < candidate!.packed)) {
                    bestDistance = distance
                    candidate = sample
                }
            }
            guard let candidate, bestDistance > 1e-9 else { break }
            centers.append(candidate)
        }

        let actualK = centers.count
        for _ in 0..<10 {
            var clusters = Array(repeating: Cluster(sum: CoverRGB(r: 0, g: 0, b: 0), count: 0), count: actualK)
            for sample in samples {
                let nearest = nearestCenter(to: sample, centers: centers)
                clusters[nearest].sum.r += sample.r
                clusters[nearest].sum.g += sample.g
                clusters[nearest].sum.b += sample.b
                clusters[nearest].count += 1
            }
            let next = (0..<actualK).map { index -> CoverRGB in
                clusters[index].count > 0 ? clusters[index].mean : centers[index]
            }
            if next == centers { break }
            centers = next
        }

        var clusters = Array(repeating: Cluster(sum: CoverRGB(r: 0, g: 0, b: 0), count: 0), count: actualK)
        for sample in samples {
            let nearest = nearestCenter(to: sample, centers: centers)
            clusters[nearest].sum.r += sample.r
            clusters[nearest].sum.g += sample.g
            clusters[nearest].sum.b += sample.b
            clusters[nearest].count += 1
        }

        let total = Double(samples.count)
        var extracted = clusters.enumerated().compactMap { index, cluster -> (CoverRGB, Double)? in
            guard cluster.count > 0 else { return nil }
            let ratio = Double(cluster.count) / total
            guard ratio >= minimumRatio else { return nil }
            return (cluster.mean, ratio)
        }
        extracted.sort {
            if $0.1 != $1.1 { return $0.1 > $1.1 }
            return $0.0.packed < $1.0.packed
        }
        guard let primary = extracted.first?.0 else { return .fallback(.darkGray) }

        var colors = extracted.map { $0.0.uiColor }
        var ratios = extracted.map(\.1)

        // Filtering tiny clusters can leave one or two colors. Keep the
        // primary hue and add lighter/darker shades until three exist.
        if colors.count < 3 {
            let shades = shadesOfPrimary(primary, needing: 3 - colors.count)
            for shade in shades {
                colors.append(shade.uiColor)
                ratios.append(max(0.001, (1.0 - ratios.reduce(0, +)) / Double(3 - colors.count + 1)))
            }
        }
        return CoverPalette(colors: colors, ratios: ratios)
    }

    private static func nearestCenter(to sample: CoverRGB, centers: [CoverRGB]) -> Int {
        var best = 0
        var bestDistance = Double.greatestFiniteMagnitude
        for (index, center) in centers.enumerated() {
            let dr = sample.r - center.r
            let dg = sample.g - center.g
            let db = sample.b - center.b
            let distance = dr * dr + dg * dg + db * db
            if distance < bestDistance {
                bestDistance = distance
                best = index
            }
        }
        return best
    }

    private static func shadesOfPrimary(_ rgb: CoverRGB, needing count: Int) -> [CoverRGB] {
        let hsb = hsbComponents(rgb)
        let value = hsb.brightness
        let candidates: [CoverRGB] = [
            rgbFromHSB(hue: hsb.hue, saturation: max(0.02, hsb.saturation * 0.72), brightness: min(1, value * 1.12 + 0.08)),
            rgbFromHSB(hue: hsb.hue, saturation: min(1, hsb.saturation * 1.10), brightness: max(0.08, value * 0.55)),
            rgbFromHSB(hue: hsb.hue, saturation: max(0.0, hsb.saturation * 0.55), brightness: min(1, value * 1.25 + 0.18)),
            rgbFromHSB(hue: hsb.hue, saturation: min(1, hsb.saturation + 0.08), brightness: max(0.04, value * 0.36))
        ]
        var result: [CoverRGB] = [rgb]
        for candidate in candidates where result.count < 1 + count {
            if !result.contains(where: { colorDistance($0, candidate) < 0.015 }) {
                result.append(candidate)
            }
        }
        var fallbackStep = 0.12
        var brightness = value
        while result.count < 1 + count && fallbackStep < 1 {
            brightness = max(0.02, brightness - fallbackStep)
            let candidate = rgbFromHSB(hue: hsb.hue, saturation: hsb.saturation, brightness: brightness)
            if !result.contains(where: { colorDistance($0, candidate) < 0.01 }) {
                result.append(candidate)
            }
            fallbackStep += 0.12
        }
        return Array(result.dropFirst().prefix(count))
    }

    private static func colorDistance(_ lhs: CoverRGB, _ rhs: CoverRGB) -> Double {
        let dr = lhs.r - rhs.r, dg = lhs.g - rhs.g, db = lhs.b - rhs.b
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    private static func hsbComponents(_ rgb: CoverRGB) -> (hue: Double, saturation: Double, brightness: Double) {
        let maxValue = max(rgb.r, max(rgb.g, rgb.b))
        let minValue = min(rgb.r, min(rgb.g, rgb.b))
        let delta = maxValue - minValue
        var hue = 0.0
        if delta > 0 {
            if maxValue == rgb.r {
                hue = ((rgb.g - rgb.b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxValue == rgb.g {
                hue = (rgb.b - rgb.r) / delta + 2
            } else {
                hue = (rgb.r - rgb.g) / delta + 4
            }
            hue /= 6
            if hue < 0 { hue += 1 }
        }
        let saturation = maxValue == 0 ? 0 : delta / maxValue
        return (hue, saturation, maxValue)
    }

    private static func rgbFromHSB(hue: Double, saturation: Double, brightness: Double) -> CoverRGB {
        let hueSector = (hue - hue.rounded(.down)) * 6
        let chroma = brightness * saturation
        let x = chroma * (1 - abs(hueSector.truncatingRemainder(dividingBy: 2) - 1))
        let offset = brightness - chroma
        var r = 0.0
        var g = 0.0
        var b = 0.0
        switch hueSector {
        case 0..<1: r = chroma; g = x; b = 0
        case 1..<2: r = x; g = chroma; b = 0
        case 2..<3: r = 0; g = chroma; b = x
        case 3..<4: r = 0; g = x; b = chroma
        case 4..<5: r = x; g = 0; b = chroma
        default: r = chroma; g = 0; b = x
        }
        return CoverRGB(r: r + offset, g: g + offset, b: b + offset)
    }
}

@MainActor
final class CoverPaletteCache {
    static let shared = CoverPaletteCache()
    static let defaultCapacity = 200

    let capacity: Int
    private let extractor: (UIImage) -> CoverPalette
    private var storage: [String: CoverPalette] = [:]
    private var usage: [String] = []

    init(
        capacity: Int = CoverPaletteCache.defaultCapacity,
        extractor: @escaping (UIImage) -> CoverPalette = { CoverColorExtractor.palette(from: $0) }
    ) {
        self.capacity = max(1, capacity)
        self.extractor = extractor
    }

    var count: Int { storage.count }

    func cachedPalette(forKey key: String) -> CoverPalette? {
        guard let palette = storage[key] else { return nil }
        usage.removeAll { $0 == key }
        usage.append(key)
        return palette
    }

    func store(_ palette: CoverPalette, forKey key: String) {
        storage[key] = palette
        usage.removeAll { $0 == key }
        usage.append(key)
        while usage.count > capacity {
            let evicted = usage.removeFirst()
            storage.removeValue(forKey: evicted)
        }
    }

    /// The cover URL string is the only cache key. A changed URL is a miss
    /// even when the artwork bytes happen to look the same.
    func palette(for url: URL, image: UIImage) async -> CoverPalette {
        await palette(forKey: url.absoluteString, image: image)
    }

    func palette(forKey key: String, image: UIImage) async -> CoverPalette {
        if let cached = cachedPalette(forKey: key) {
            CodaLog.logger.notice("palette cache hit key=\(key, privacy: .public) \(CodaLog.paletteDescription(cached), privacy: .public)")
            return cached
        }
        CodaLog.logger.notice("palette extract start key=\(key, privacy: .public)")
        let extractor = self.extractor
        let extracted: CoverPalette = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: extractor(image))
            }
        }
        store(extracted, forKey: key)
        CodaLog.logger.notice("palette extract done key=\(key, privacy: .public) \(CodaLog.paletteDescription(extracted), privacy: .public)")
        return extracted
    }
}

enum CodaAmbientMotion {
    static let loopSeconds: Double = 20

    /// Four distinct closed trajectories that all return to their start at
    /// 20 seconds. The values are normalized to the view's width/height.
    static func normalizedPosition(index: Int, elapsed: Double) -> CGPoint {
        let phase = (elapsed / loopSeconds) * 2 * Double.pi
        switch ((index % 4) + 4) % 4 {
        case 0:
            return CGPoint(
                x: 0.32 + 0.23 * cos(phase),
                y: 0.34 + 0.20 * sin(phase)
            )
        case 1:
            return CGPoint(
                x: 0.68 + 0.24 * sin(phase + 0.9),
                y: 0.32 + 0.23 * cos(phase * 2 + 0.4)
            )
        case 2:
            return CGPoint(
                x: 0.50 + 0.29 * cos(phase + 2.1),
                y: 0.66 + 0.24 * sin(phase + 1.3)
            )
        default:
            return CGPoint(
                x: 0.52 + 0.25 * sin(phase + 3.0),
                y: 0.56 + 0.27 * cos(phase + 2.4)
            )
        }
    }
}
