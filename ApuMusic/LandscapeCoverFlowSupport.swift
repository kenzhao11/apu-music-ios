import Foundation

/// build30: 播放页 / FM 页横屏封面流的数据与日志口径。
/// 只做纯数据转换，视图继续复用既有 `CodaCoverFlowView`（角度/倒影/压暗/触感参数不变）。
enum LandscapeCoverFlowSupport {
    static func item(for track: Track) -> CodaCoverFlowItem {
        CodaCoverFlowItem(
            id: track.id,
            title: track.song,
            subtitle: track.singer,
            artworkURL: track.artworkURL(tier: "large"),
            fallbackURL: track.artworkURL(tier: "medium")
        )
    }

    static func queueItems(_ tracks: [Track]) -> [CodaCoverFlowItem] {
        tracks.map(item(for:))
    }

    /// FM 横屏：本次已播过的歌在左，当前歌在中间，已预取的下一首在右（没有就不显示）。
    static func fmItems(
        played: [Track],
        current: Track?,
        next: Track?
    ) -> (items: [CodaCoverFlowItem], focusID: String?) {
        var tracks: [Track] = []
        var seen = Set<String>()
        for track in played where track.id != current?.id {
            guard seen.insert(track.id).inserted else { continue }
            tracks.append(track)
        }
        if let current, seen.insert(current.id).inserted {
            tracks.append(current)
        }
        if let next, next.id != current?.id, seen.insert(next.id).inserted {
            tracks.append(next)
        }
        return (tracks.map(item(for:)), current?.id)
    }

    /// 封面流打开或切歌时的居中目标：优先当前歌，找不到时回落到首张。
    static func focusIndex(itemIDs: [String], focusID: String?) -> Int {
        guard !itemIDs.isEmpty else { return 0 }
        if let focusID, let index = itemIDs.firstIndex(of: focusID) { return index }
        return 0
    }

    static func appearLog(screen: String, items: Int, index: Int) -> String {
        "coverflow appear screen=\(screen) items=\(items) index=\(index)"
    }
}
