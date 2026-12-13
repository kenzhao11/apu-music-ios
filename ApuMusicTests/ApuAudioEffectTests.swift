import XCTest
@testable import ApuMusic

/// 阿噗音效预设参数：只模仿听感方向，不使用任何品牌名称或官方算法。
/// 这里钉住：频段增益范围、限幅上限、外放/耳机两套、展宽/交叉馈送、
/// 虚拟低音只在外放版、全景压缩、自定义 10 段钳制。
final class ApuAudioEffectTests: XCTestCase {
    private func params(_ preset: AudioEffectPreset, _ route: AudioRoute) -> EffectParams {
        AudioEffectPresets.params(preset, route: route, customGainsDB: Array(repeating: 0.0, count: 10))
    }

    func testAllPresetsRespectGainAndCeilingLimits() {
        for preset in AudioEffectPreset.allCases where preset != .off {
            for route in [AudioRoute.speaker, AudioRoute.headphone] {
                let p = params(preset, route)
                for band in p.bands {
                    XCTAssertLessThanOrEqual(abs(band.gainDB), 12, "\(preset) \(route) band gain out of range")
                    XCTAssertGreaterThan(band.frequency, 0)
                }
                XCTAssertLessThanOrEqual(p.ceilingDB, -1.0, "limiter ceiling must stay at or below -1 dBFS")
                XCTAssertGreaterThanOrEqual(p.ratio, 1.0)
                XCTAssertLessThanOrEqual(p.widen, 1.0)
                XCTAssertGreaterThanOrEqual(p.widen, 0.0)
                XCTAssertLessThanOrEqual(p.crossfeed, 0.5)
                XCTAssertGreaterThanOrEqual(p.virtualBass, 0.0)
                XCTAssertLessThanOrEqual(p.virtualBass, 1.0)
            }
        }
    }

    func testStudioPresetMatchesHarmanDirection() {
        // 录音室：105Hz 以下架式提升、中频近乎平直、3kHz 附近适度提升、10kHz 以上平缓下降。
        let p = params(.studio, .headphone)
        let lowShelf = p.bands.first { $0.kind == .lowShelf && $0.frequency < 200 }
        XCTAssertNotNil(lowShelf)
        XCTAssertGreaterThan(lowShelf!.gainDB, 3)
        XCTAssertLessThanOrEqual(lowShelf!.gainDB, 6)
        let presence = p.bands.filter { $0.kind == .peaking && (2500...4000).contains($0.frequency) }
        XCTAssertTrue(presence.contains { $0.gainDB > 0 }, "3kHz presence lift")
        let highShelf = p.bands.first { $0.kind == .highShelf }
        XCTAssertNotNil(highShelf)
        XCTAssertLessThan(highShelf!.gainDB, 0, "top shelf rolls off")
        let mids = p.bands.filter { $0.kind == .peaking && (300...1800).contains($0.frequency) }
        XCTAssertTrue(mids.allSatisfy { abs($0.gainDB) <= 2 }, "mids stay nearly flat")
    }

    func testSpeakerAndHeadphoneVariantsDiffer() {
        // 全景耳机版有交叉馈送防脑内感，外放版没有；外放版有虚拟低音，耳机版不用硬推。
        XCTAssertGreaterThan(params(.panorama, .headphone).crossfeed, 0)
        XCTAssertEqual(params(.panorama, .speaker).crossfeed, 0)
        XCTAssertGreaterThan(params(.speakerBoost, .speaker).virtualBass, 0)
        XCTAssertLessThan(params(.speakerBoost, .headphone).virtualBass,
                          params(.speakerBoost, .speaker).virtualBass)
        XCTAssertGreaterThan(params(.panorama, .speaker).widen, params(.studio, .speaker).widen)
    }

    func testCustomEQClampsToTenBands() {
        let gains = [100.0, -100.0] + Array(repeating: 3.0, count: 8)
        let p = AudioEffectPresets.params(.custom, route: .speaker, customGainsDB: gains)
        XCTAssertEqual(p.bands.count, 10)
        XCTAssertEqual(p.bands.first?.gainDB, 12)
        XCTAssertEqual(p.bands[1].gainDB, -12)
        XCTAssertEqual(p.bands.first?.frequency, 31)
        XCTAssertEqual(p.bands.last?.frequency, 16000)
    }

    func testOffPresetIsBypass() {
        let p = params(.off, .speaker)
        XCTAssertTrue(p.bands.isEmpty)
        XCTAssertEqual(p.widen, 0)
        XCTAssertEqual(p.virtualBass, 0)
        XCTAssertEqual(p.ratio, 1)
    }

    func testQualityTierLowering() {
        XCTAssertEqual(PlaybackQuality.lossless.lowered(), .high)
        XCTAssertEqual(PlaybackQuality.high.lowered(), .standard)
        XCTAssertEqual(PlaybackQuality.standard.lowered(), .standard)
        XCTAssertEqual(PlaybackQuality.hires.lowered(), .lossless)
    }

    func testQualityBadgeLabelFromDeliveredFormat() {
        XCTAssertEqual(PlaybackQualityBadge.label(format: "flac", bitrate: 921_000, tier: .lossless), "无损")
        XCTAssertEqual(PlaybackQualityBadge.label(format: "mp3", bitrate: 320_000, tier: .high), "320k")
        XCTAssertEqual(PlaybackQualityBadge.label(format: "mp3", bitrate: 128_000, tier: .standard), "128k")
        XCTAssertEqual(PlaybackQualityBadge.label(format: nil, bitrate: nil, tier: .lossless), "无损")
        XCTAssertEqual(PlaybackQualityBadge.label(format: nil, bitrate: nil, tier: .high), "320k")
    }

    /// build20 真机（Hark/Pinky 21:33）: 外放预设听不出变化——旧外放参数把增益
    /// 主要堆在 70–150Hz，手机扬声器放不出来。钉住：每个非关闭预设的外放版在
    /// 200Hz–6kHz 有可闻的正增益，且 200Hz 以下的增益占比不得盖过中频。
    func testSpeakerPresetsAudibleInMidBand() {
        let minimums: [AudioEffectPreset: Double] = [
            .studio: 5, .warm: 4, .panorama: 5, .speakerBoost: 8, .bass: 4, .vocal: 6,
        ]
        for (preset, minimum) in minimums {
            let p = params(preset, .speaker)
            let midPositive = p.bands
                .filter { $0.kind == .peaking && (200...6000).contains($0.frequency) }
                .map { max($0.gainDB, 0) }
                .reduce(0, +)
            XCTAssertGreaterThanOrEqual(midPositive, minimum,
                "\(preset) speaker 200Hz–6kHz positive peaking gain must be audible (>=\(minimum)dB total)")
            let subGain = p.bands
                .filter { $0.frequency < 200 }
                .map { abs($0.gainDB) }
                .reduce(0, +)
            XCTAssertLessThanOrEqual(subGain, midPositive,
                "\(preset) speaker must not spend most of its gain below 200Hz")
        }
    }

    /// build20: 外放版低音不得靠 150Hz 以下硬推（扬声器放不出来），应靠虚拟低音
    /// 谐波；耳机版保留低频架（耳机能放出来）。
    func testSpeakerBassUsesVirtualBassNotSubShelf() {
        let speaker = params(.bass, .speaker)
        XCTAssertFalse(speaker.bands.contains { $0.frequency < 150 && $0.gainDB > 2 },
            "speaker bass must not boost below 150Hz directly")
        XCTAssertGreaterThanOrEqual(speaker.virtualBass, 0.5, "speaker bass relies on virtual bass harmonics")
        let headphone = params(.bass, .headphone)
        XCTAssertTrue(headphone.bands.contains { $0.frequency < 150 && $0.gainDB >= 5 },
            "headphone bass keeps the real sub shelf")
    }

    /// build20 调试开关：极端 EQ「电话音」预设必须存在（rawValue 查找，老代码上
    /// 为 nil → 红），且不进快捷循环——循环操作永远碰不到它，只有设置里
    /// 打开调试开关后才可选。
    func testDebugPhonePresetExistsOutsideCycle() {
        let debug = AudioEffectPreset(rawValue: "电话音（调试）")
        XCTAssertNotNil(debug, "hidden extreme-EQ debug preset must exist")
        guard let debug else { return }
        XCTAssertFalse(AudioEffectPreset.cycleOrder.contains(debug))
        for preset in AudioEffectPreset.cycleOrder {
            XCTAssertNotEqual(preset.next(), debug, "cycle must never land on the debug preset")
        }
        // 1kHz 以下多段深切（单段受 ±12dB 上限约束，靠多段叠加出电话音效果）。
        let p = params(debug, .speaker)
        let deepBands = p.bands.filter { $0.frequency < 1000 && $0.gainDB <= -10 }
        XCTAssertGreaterThanOrEqual(deepBands.count, 3, "deep cuts below 1kHz make it unmistakable")
        XCTAssertTrue(p.bands.contains { (2000...4000).contains($0.frequency) && $0.gainDB >= 4 },
            "voice-band boost completes the telephone effect")
    }

    /// 回归（审核二轮）：makeTap 用 takeUnretainedValue 取出创建引用时没人平衡
    /// MTAudioProcessingTapCreate 的 +1，每次切预设/路由都漏一个 tap 且其状态
    /// 永不经 unprepare 释放。钉住所有权转移：用第二个强引用托住 tap 后，第一个
    /// Swift 引用置 nil 必须让 retain count 恰好降 1（创建引用随 ARC 释放）；
    /// 若只有借来的引用，置 nil 不减计数、创建引用泄漏。
    func testMakeTapTransfersCreationOwnershipToARC() {
        var tap = AudioEffectTapFactory.makeTap(params: params(.studio, .headphone))
        XCTAssertNotNil(tap)
        var holder = tap
        guard let held = holder else { return }
        let before = CFGetRetainCount(held)
        tap = nil
        let after = CFGetRetainCount(held)
        holder = nil
        XCTAssertEqual(after, before - 1, "ARC release must hand back the creation reference (takeRetainedValue)")
    }

    /// build20: 调试预设只在调试开关打开时出现在设置列表；快捷循环永远不落到它。
    func testDebugPhoneVisibilityFollowsToggle() {
        XCTAssertFalse(AudioEffectPreset.settingsVisible(debugEnabled: false).contains(.debugPhone))
        XCTAssertTrue(AudioEffectPreset.settingsVisible(debugEnabled: true).contains(.debugPhone))
        XCTAssertEqual(AudioEffectPreset.debugPhone.next(), .studio, "next() from the debug preset returns to the first cycle preset")
    }

    /// build20: ephemeral 选源用源站 song id 拼 tmp-- selected_id；默认仍用数字行 id。
    func testPlaybackTargetEphemeralSelection() {
        let track = Track(id: "938", platform: "tencent", song: "测试歌", singer: "测试歌手",
                          sourceId: "abc123", selectedId: "938")
        XCTAssertEqual(PlaybackTarget(track: track).selectedId, "938")
        XCTAssertEqual(PlaybackTarget(track: track, ephemeralSelection: true).selectedId, "tmp--tencent--abc123")
        let noSource = Track(id: "939", platform: "tencent", song: "测试歌", singer: "测试歌手", selectedId: "939")
        XCTAssertEqual(PlaybackTarget(track: noSource, ephemeralSelection: true).selectedId, "939",
            "no platform source id falls back to the numeric row id")
    }

    /// build20: 数字任务死于网络/额度（-1008 类）且曲目带源站 id 时，立刻丢弃
    /// 改建 ephemeral 任务；已是 tmp--、无源站 id、或非网络错误都不改道。
    func testPrefetchRecoveryRecreatesEphemeralOnlyForDeadNumericTasks() {
        let numeric = Track(id: "938", platform: "tencent", song: "测试歌", singer: "测试歌手",
                            sourceId: "abc123", selectedId: "938")
        XCTAssertTrue(PrefetchRecovery.shouldRecreateEphemeral(error: URLError(.cannotConnectToHost), track: numeric))
        let alreadyEphemeral = Track(id: "sp1", platform: "tencent", song: "测试歌", singer: "测试歌手",
                                     sourceId: "abc123", selectedId: "tmp--tencent--abc123")
        XCTAssertFalse(PrefetchRecovery.shouldRecreateEphemeral(error: URLError(.cannotConnectToHost), track: alreadyEphemeral))
        let noSource = Track(id: "939", platform: "tencent", song: "测试歌", singer: "测试歌手", selectedId: "939")
        XCTAssertFalse(PrefetchRecovery.shouldRecreateEphemeral(error: URLError(.cannotConnectToHost), track: noSource))
        XCTAssertFalse(PrefetchRecovery.shouldRecreateEphemeral(error: PlaybackError.unavailable("x"), track: numeric))
        XCTAssertTrue(PrefetchRecovery.prefetchUsesEphemeral(track: numeric))
        XCTAssertFalse(PrefetchRecovery.prefetchUsesEphemeral(track: noSource))
    }
}
