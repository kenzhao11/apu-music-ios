import AVFoundation
import Foundation
import OSLog

/// 把当前音效预设挂到 AVPlayerItem 上（MTAudioProcessingTap）。
/// 预设为「关闭」或建 tap 失败时卸下 audioMix，回到原始直通。
/// build20: 每条失败路径都打 effect 日志（原因 public），不再静默直通——
/// 真机验收时按 subsystem=ApuMusic/category=effect 抓日志即可定位。
enum AudioEffectTapFactory {
    static let effectLogger = Logger(subsystem: "ApuMusic", category: "effect")

    static func makeTap(params: EffectParams) -> MTAudioProcessingTap? {
        let bands = Array(params.bands.prefix(12))
        let freqs = bands.map(\.frequency)
        let gains = bands.map(\.gainDB)
        let qs = bands.map(\.q)
        let kinds = bands.map { band -> Int32 in
            switch band.kind {
            case .lowShelf: return 0
            case .peaking: return 1
            case .highShelf: return 2
            }
        }
        let raw = freqs.withUnsafeBufferPointer { f in
            gains.withUnsafeBufferPointer { g in
                qs.withUnsafeBufferPointer { q in
                    kinds.withUnsafeBufferPointer { k in
                        ApuAudioTapCreateFlat(
                            Int32(bands.count), f.baseAddress, g.baseAddress, q.baseAddress, k.baseAddress,
                            params.thresholdDB, params.ratio, params.attackMs, params.releaseMs,
                            params.makeupDB, params.widen, params.crossfeed, params.virtualBass,
                            params.ceilingDB)
                    }
                }
            }
        }
        // ApuAudioTapCreateFlat 遵循 Create 规则返回 +1 引用：用 takeRetainedValue
        // 把创建引用转移给 ARC，ARC 释放时自动 CFRelease（走 finalize 释放状态）；
        // audioMix 的 inputParameters 会再 retain 一次，替换 audioMix 后旧 tap 才能回收。
        return raw?.takeRetainedValue()
    }

    static func isBypass(_ params: EffectParams) -> Bool {
        params.bands.isEmpty && params.ratio <= 1 && params.widen == 0 && params.virtualBass == 0 && params.crossfeed == 0
    }

    /// 挂 tap 需要音频轨道；资产未加载完时返回 false，readyToPlay 后重试。
    @discardableResult
    static func apply(params: EffectParams, to item: AVPlayerItem) -> Bool {
        if isBypass(params) {
            item.audioMix = nil
            effectLogger.info("effect apply bypass (直通) bands=0")
            return true
        }
        guard let track = item.asset.tracks(withMediaType: .audio).first else {
            effectLogger.error("effect apply failed reason=noAudioTrack bands=\(params.bands.count, privacy: .public) itemStatus=\(item.status.rawValue, privacy: .public)")
            return false
        }
        guard let tap = makeTap(params: params) else {
            item.audioMix = nil
            effectLogger.error("effect apply failed reason=makeTapFailed bands=\(params.bands.count, privacy: .public) makeupDB=\(params.makeupDB, privacy: .public)")
            return false
        }
        let mix = AVMutableAudioMix()
        let input = AVMutableAudioMixInputParameters(track: track)
        // `audioTap` is an Objective-C-only setter in the Swift overlay;
        // call it through the runtime selector.
        let setTap = Selector(("setAudioTap:"))
        guard input.responds(to: setTap) else {
            item.audioMix = nil
            effectLogger.error("effect apply failed reason=noAudioTapSetter bands=\(params.bands.count, privacy: .public)")
            return false
        }
        input.perform(setTap, with: tap)
        mix.inputParameters = [input]
        item.audioMix = mix
        effectLogger.info("effect apply ok bands=\(params.bands.count, privacy: .public) makeupDB=\(params.makeupDB, privacy: .public) widen=\(params.widen, privacy: .public) virtualBass=\(params.virtualBass, privacy: .public)")
        return true
    }
}
