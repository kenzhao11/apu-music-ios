import Foundation
import CoreFoundation
import UIKit

/// Ken's build11 interaction specification; no inference about Spotify's UI.
enum Build11Policy {
    static let searchDelayMilliseconds = 300
    static func bestArtist(in artists: [ArtistSummary], query: String) -> ArtistSummary? {
        let key = normalized(query)
        guard !key.isEmpty else { return nil }
        return artists.first { normalized($0.name) == key }
            ?? artists.first { normalized($0.name).contains(key) || key.contains(normalized($0.name)) }
    }
    private static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "zh_Hans_CN"))
            .filter { !$0.isWhitespace }
    }
    static func popularCount(total: Int, expanded: Bool) -> Int { min(total, expanded ? 10 : 5) }
    static func artistImageURL(_ cover: String?, pixels: Int) -> URL? {
        Track.artworkURL(cover, tier: pixels >= 640 ? "large" : "medium")
    }
    static func coverColor(_ image: UIImage) -> UIColor {
        guard let cgImage = image.cgImage else { return .darkGray }
        var rgba: [UInt8] = [0, 0, 0, 255]
        let sampled = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: 1, height: 1,
                                          bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard sampled else { return .darkGray }
        // Darken the sampled cover color so white active lyrics remain legible.
        let scale: CGFloat = 0.55
        return UIColor(red: CGFloat(rgba[0]) / 255 * scale, green: CGFloat(rgba[1]) / 255 * scale,
                       blue: CGFloat(rgba[2]) / 255 * scale, alpha: 1)
    }
    static func isQishuiLink(_ value: String) -> Bool {
        guard let url = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), ["https", "http"].contains(scheme),
              let host = url.host?.lowercased() else { return false }
        let path = url.path.lowercased().split(separator: "/").map(String.init)
        if host == "qishui.douyin.com" || host == "qishui.com" || host.hasSuffix(".qishui.com") { return true }
        // A literal named music-collection path remains recognizable without
        // matching arbitrary query strings or occurrences inside other words.
        if path.count >= 2, path[0] == "qishui", ["playlist", "album"].contains(path[1]) { return true }
        guard host == "douyin.com" || host == "www.douyin.com" else { return false }
        return path.count >= 2 && path[0] == "share" && (path[1] == "playlist" || path[1] == "album")
    }
    static func isQishuiPlatform(_ platform: String?) -> Bool {
        guard let platform else { return false }
        let key = normalized(platform)
        return key == "qishui" || key == "汽水" || key == "汽水音乐" || key == "qishuimusic"
    }
    static func importNotice(platform: String?, truncated: Bool, count: Int) -> String? {
        guard truncated else { return nil }
        if platform == "spotify" {
            return "已导入前 50 首（成功导入 \(count) 首；未匹配歌曲已跳过）。"
        }
        return "公开页面只列出部分歌曲，剩下的没导入。"
    }
}

struct LyricsFollowPolicy {
    private var dragging = false
    private var resumeAt: TimeInterval = 0
    mutating func beginDragging() { dragging = true }
    mutating func endDragging(at now: TimeInterval) { dragging = false; resumeAt = now + 3 }
    func canFollow(at now: TimeInterval) -> Bool { !dragging && now >= resumeAt }
}
