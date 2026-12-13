import Foundation

/// 阿噗音效：只模仿听感方向（公开目标曲线与一般调音思路），
/// 不使用任何品牌名称、商标或官方算法。每个预设分外放版与耳机版两套参数。
enum AudioRoute: Equatable {
    case speaker
    case headphone
}

enum AudioEffectPreset: String, CaseIterable, Identifiable {
    case studio = "录音室"
    case warm = "温暖"
    case panorama = "全景"
    case speakerBoost = "外放增强"
    case bass = "低音增强"
    case vocal = "人声"
    case custom = "自定义"
    case off = "关闭"

    var id: String { rawValue }

    /// 快捷按钮循环顺序（关闭在最后）。
    static let cycleOrder: [AudioEffectPreset] = [.studio, .warm, .panorama, .speakerBoost, .bass, .vocal, .custom, .off]

    func next() -> AudioEffectPreset {
        let order = Self.cycleOrder
        let index = order.firstIndex(of: self) ?? 0
        return order[(index + 1) % order.count]
    }
}

struct EQBand: Equatable {
    enum Kind: Equatable { case lowShelf, peaking, highShelf }
    var frequency: Double
    var gainDB: Double
    var q: Double
    var kind: Kind
}

struct EffectParams: Equatable {
    var bands: [EQBand] = []
    var thresholdDB: Double = -18
    var ratio: Double = 2
    var attackMs: Double = 10
    var releaseMs: Double = 200
    var makeupDB: Double = 0
    /// M/S 立体声展宽强度 0…1（0 = 不动）。
    var widen: Double = 0
    /// 耳机交叉馈送量 0…0.5（把对侧声道轻微混入，减脑内感）。
    var crossfeed: Double = 0
    /// 虚拟低音谐波混合量 0…1（外放版专用，耳机版不用硬推）。
    var virtualBass: Double = 0
    /// 输出限幅峰值上限（dBFS），任何预设不高于 -1dB。
    var ceilingDB: Double = -1.2
}

enum AudioEffectPresets {
    static let customBandFrequencies: [Double] = [31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]

    static func params(_ preset: AudioEffectPreset, route: AudioRoute, customGainsDB: [Double]) -> EffectParams {
        switch preset {
        case .off:
            return EffectParams(bands: [], thresholdDB: 0, ratio: 1, attackMs: 10, releaseMs: 200,
                                  makeupDB: 0, widen: 0, crossfeed: 0, virtualBass: 0, ceilingDB: -1.0)
        case .studio:
            // 哈曼式目标的听感方向：低频架提升、中频平直、3kHz 适度提升、顶部平缓下降。
            // 外放版按手机扬声器修正，低频提升更保守。
            var p = EffectParams(bands: [
                EQBand(frequency: 105, gainDB: route == .speaker ? 4.0 : 5.0, q: 0.8, kind: .lowShelf),
                EQBand(frequency: 300, gainDB: -0.5, q: 0.9, kind: .peaking),
                EQBand(frequency: 1000, gainDB: 0.5, q: 0.9, kind: .peaking),
                EQBand(frequency: 3000, gainDB: 2.5, q: 1.1, kind: .peaking),
                EQBand(frequency: 10000, gainDB: route == .speaker ? -2.5 : -1.5, q: 0.7, kind: .highShelf),
            ], thresholdDB: -18, ratio: 2, attackMs: 10, releaseMs: 180, makeupDB: 2.5)
            p.ceilingDB = -1.2
            return p
        case .warm:
            return EffectParams(bands: [
                EQBand(frequency: 200, gainDB: route == .speaker ? 2.5 : 2.0, q: 0.8, kind: .lowShelf),
                EQBand(frequency: 400, gainDB: route == .speaker ? 1.8 : 1.5, q: 0.8, kind: .peaking),
                EQBand(frequency: 3000, gainDB: -0.5, q: 0.9, kind: .peaking),
                EQBand(frequency: 6000, gainDB: -2.0, q: 1.0, kind: .peaking),
                EQBand(frequency: 8000, gainDB: -1.5, q: 0.7, kind: .highShelf),
            ], thresholdDB: -20, ratio: 1.8, attackMs: 15, releaseMs: 220, makeupDB: 1.5)
        case .panorama:
            // 全景：M/S 展宽 + 多段压缩做响度均衡；耳机版加交叉馈送防脑内感。
            var p = EffectParams(bands: [
                EQBand(frequency: 100, gainDB: route == .speaker ? 3.5 : 3.0, q: 0.8, kind: .lowShelf),
                EQBand(frequency: 250, gainDB: route == .speaker ? 1.5 : 1.0, q: 0.9, kind: .peaking),
                EQBand(frequency: 3000, gainDB: 2.0, q: 1.0, kind: .peaking),
                EQBand(frequency: 12000, gainDB: 0.5, q: 0.7, kind: .highShelf),
            ], thresholdDB: -20, ratio: 3, attackMs: 15, releaseMs: 250, makeupDB: 4)
            p.widen = route == .speaker ? 0.35 : 0.18
            p.crossfeed = route == .speaker ? 0 : 0.12
            p.virtualBass = route == .speaker ? 0.1 : 0
            return p
        case .speakerBoost:
            // 外放增强：补 80–250Hz 与 2–4kHz，虚拟低音 + 轻度压缩提响度。
            var p = EffectParams(bands: route == .speaker ? [
                EQBand(frequency: 150, gainDB: 4.0, q: 0.8, kind: .lowShelf),
                EQBand(frequency: 250, gainDB: 2.5, q: 0.9, kind: .peaking),
                EQBand(frequency: 3000, gainDB: 3.0, q: 1.0, kind: .peaking),
                EQBand(frequency: 6000, gainDB: 1.0, q: 1.0, kind: .peaking),
            ] : [
                EQBand(frequency: 120, gainDB: 2.5, q: 0.8, kind: .lowShelf),
                EQBand(frequency: 3000, gainDB: 2.0, q: 1.0, kind: .peaking),
            ], thresholdDB: route == .speaker ? -16 : -18,
               ratio: route == .speaker ? 3 : 2.5, attackMs: 12, releaseMs: 200,
               makeupDB: route == .speaker ? 5 : 3)
            p.virtualBass = route == .speaker ? 0.5 : 0.15
            return p
        case .bass:
            var p = EffectParams(bands: route == .speaker ? [
                EQBand(frequency: 80, gainDB: 3.5, q: 0.8, kind: .lowShelf),
                EQBand(frequency: 150, gainDB: 3.0, q: 0.9, kind: .peaking),
            ] : [
                EQBand(frequency: 70, gainDB: 6.0, q: 0.8, kind: .lowShelf),
                EQBand(frequency: 150, gainDB: 2.5, q: 0.9, kind: .peaking),
            ], thresholdDB: -18, ratio: 2.5, attackMs: 12, releaseMs: 200, makeupDB: 3)
            p.virtualBass = route == .speaker ? 0.6 : 0
            return p
        case .vocal:
            return EffectParams(bands: [
                EQBand(frequency: 250, gainDB: -2.0, q: 1.1, kind: .peaking),
                EQBand(frequency: 1000, gainDB: 1.5, q: 1.0, kind: .peaking),
                EQBand(frequency: 3000, gainDB: 3.0, q: 1.1, kind: .peaking),
                EQBand(frequency: 8000, gainDB: 1.0, q: 0.7, kind: .highShelf),
            ], thresholdDB: -20, ratio: 2, attackMs: 12, releaseMs: 200, makeupDB: 2)
        case .custom:
            let gains = (0..<10).map { i -> Double in
                let raw = i < customGainsDB.count ? customGainsDB[i] : 0
                return min(12, max(-12, raw))
            }
            return EffectParams(
                bands: zip(Self.customBandFrequencies, gains).map {
                    EQBand(frequency: $0, gainDB: $1, q: 1.0, kind: .peaking)
                },
                thresholdDB: -18, ratio: 2, attackMs: 12, releaseMs: 200, makeupDB: 1.5)
        }
    }
}

/// 持久化的音频偏好：音质档位、音效预设、自定义 10 段增益。
enum AudioPreferences {
    private static let qualityKey = "audio.qualityTier"
    private static let presetKey = "audio.effectPreset"
    private static let customGainsKey = "audio.customEQGains"

    static var qualityTier: PlaybackQuality {
        get {
            let raw = UserDefaults.standard.string(forKey: qualityKey) ?? ""
            return PlaybackQuality(rawValue: raw) ?? .lossless
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: qualityKey) }
    }

    static var effectPreset: AudioEffectPreset {
        get {
            let raw = UserDefaults.standard.string(forKey: presetKey) ?? ""
            return AudioEffectPreset(rawValue: raw) ?? .studio
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: presetKey) }
    }

    static var customGainsDB: [Double] {
        get {
            let saved = UserDefaults.standard.array(forKey: customGainsKey) as? [Double] ?? []
            let padded = (0..<10).map { i -> Double in
                let raw = i < saved.count ? saved[i] : 0
                return min(12, max(-12, raw))
            }
            return padded
        }
        set {
            let clamped = (0..<10).map { i -> Double in
                let raw = i < newValue.count ? newValue[i] : 0
                return min(12, max(-12, raw))
            }
            UserDefaults.standard.set(clamped, forKey: customGainsKey)
        }
    }

    static func params(for route: AudioRoute) -> EffectParams {
        AudioEffectPresets.params(effectPreset, route: route, customGainsDB: customGainsDB)
    }
}

extension PlaybackQuality {
    /// 降一档：无损优先拿不到/起播太慢时 ordered fallback。
    func lowered() -> PlaybackQuality {
        switch self {
        case .hires: return .lossless
        case .lossless: return .high
        case .high: return .standard
        case .standard: return .standard
        }
    }
}

/// 当前实际音质小标：优先按已交付格式/码率显示，没有才按请求档位显示。
enum PlaybackQualityBadge {
    static func label(format: String?, bitrate: Int?, tier: PlaybackQuality) -> String {
        let fmt = (format ?? "").lowercased()
        if fmt.contains("flac") || fmt.contains("alac") { return "无损" }
        if let bitrate {
            if bitrate >= 300_000 { return "320k" }
            if bitrate >= 224_000 { return "256k" }
            if bitrate >= 160_000 { return "192k" }
            if bitrate > 0 { return "128k" }
        }
        switch tier {
        case .hires, .lossless: return "无损"
        case .high: return "320k"
        case .standard: return "128k"
        }
    }
}
