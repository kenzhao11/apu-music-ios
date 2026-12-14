import Foundation

/// build22: 用手机流量时自动降到 320k 的偏好。
/// cap320（默认）：贵连接（流量/热点）下码率上限 320k（.high），低于 320k 的
/// 音源保持原样不升档；followWifi：跟随 Wi-Fi 音质设置，不封顶。
enum CellularQualityPreference: String {
    case cap320 = "cap320"
    case followWifi = "follow_wifi"
}

/// build22: 流量判定与封顶策略（纯函数，单测覆盖）。
/// 判定口径由调用方传入：NWPathMonitor path.isExpensive 或
/// usesInterfaceType(.cellular) 即算流量（连手机热点也算）。
/// 封顶只在每次解析时评估——中途切网络不打断正在播的歌，下一首生效；
/// 已预取的高于 320k 的下一首丢弃重取，切回 Wi-Fi 后下一首恢复。
enum CellularQualityPolicy {
    static func isExpensive(isExpensive: Bool, usesCellular: Bool) -> Bool {
        isExpensive || usesCellular
    }

    static func isCapped(expensive: Bool, pref: CellularQualityPreference) -> Bool {
        expensive && pref == .cap320
    }

    static func effectiveQuality(requested: PlaybackQuality, expensive: Bool, pref: CellularQualityPreference) -> PlaybackQuality {
        switch (requested, isCapped(expensive: expensive, pref: pref)) {
        case (.hires, true), (.lossless, true):
            return .high
        default:
            return requested
        }
    }

    static func shouldDiscardPrefetched(quality: PlaybackQuality, bitrate: Int?, expensive: Bool, pref: CellularQualityPreference) -> Bool {
        guard isCapped(expensive: expensive, pref: pref) else { return false }
        // 实际码率优先：源实际 ≤320k 时不论任务档位都保留（不升档、不误处理）；
        // 只有实际码率缺失时才按任务档位保守判断。
        if let bitrate { return bitrate > 320_000 }
        return quality == .hires || quality == .lossless
    }

    static func qualityRank(_ quality: PlaybackQuality) -> Int {
        switch quality {
        case .standard: return 0
        case .high: return 1
        case .lossless: return 2
        case .hires: return 3
        }
    }

    /// 切回 Wi-Fi：流量期按封顶档位预取的任务档位低于用户请求档位时丢弃，
    /// 由调用方按用户档位重预取；不低于用户档位的保留。按任务档位判断而非
    /// 实际码率：源实际低码率（任务已是 lossless 请求）重取也不会升档，不浪费。
    static func shouldDiscardPrefetchedOnWifiRestore(quality: PlaybackQuality, requested: PlaybackQuality) -> Bool {
        qualityRank(quality) < qualityRank(requested)
    }

    static func logLine(requested: PlaybackQuality, expensive: Bool, pref: CellularQualityPreference) -> String {
        let network = expensive ? "cellular" : "wifi"
        let cap = isCapped(expensive: expensive, pref: pref) ? "320k" : "none"
        let actual = effectiveQuality(requested: requested, expensive: expensive, pref: pref)
        return "quality network=\(network) cap=\(cap) requested=\(requested.rawValue) actual=\(actual.rawValue)"
    }

    /// 用户音质偏好变更时打的 quality 日志：requested 为变更后的新档位。
    static func logLineForQualityTierChange(newTier: PlaybackQuality, expensive: Bool, pref: CellularQualityPreference) -> String {
        logLine(requested: newTier, expensive: expensive, pref: pref)
    }
}
