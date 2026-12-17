import OSLog
import UIKit

enum CodaLog {
    static let logger = Logger(subsystem: "ApuMusic", category: "coda")

    static func rgb(_ color: UIColor) -> String {
        var r: CGFloat = 0
        var g: CGFloat = 0
        var b: CGFloat = 0
        var a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return "unknown" }
        return String(format: "rgba(%.3f,%.3f,%.3f,%.3f)", r, g, b, a)
    }

    static func paletteDescription(_ palette: CoverPalette) -> String {
        let colors = palette.colors.enumerated().map { index, color in
            let ratio = palette.ratios.indices.contains(index) ? palette.ratios[index] : 0
            return "#\(index)=\(rgb(color))@\(String(format: "%.3f", ratio))"
        }.joined(separator: " ")
        return colors.isEmpty ? "empty" : colors
    }
}
