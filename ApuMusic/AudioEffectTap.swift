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
        // build21: 不要用 responds/perform 运行时探测——真机与模拟器上
        // responds(to: "setAudioTap:") 都返回 false，build19/20 的 tap
        // 从未挂上（Ken 听不出音效；ObjC 头文件里也没有 audioTap 属性
        // 可直写，run 49127899245 编译错误为证）。setter 在 Swift 层：
        // 直接写 input.audioTap（SDK 的 Swift overlay 提供）。
        if #available(iOS 17.0, *) {
            input.audioTap = tap
        } else {
            item.audioMix = nil
            effectLogger.error("effect apply failed reason=audioTapUnavailableOS bands=\(params.bands.count, privacy: .public)")
            return false
        }
        mix.inputParameters = [input]
        item.audioMix = mix
        effectLogger.info("effect apply ok bands=\(params.bands.count, privacy: .public) makeupDB=\(params.makeupDB, privacy: .public) widen=\(params.widen, privacy: .public) virtualBass=\(params.virtualBass, privacy: .public)")
        return true
    }
}
