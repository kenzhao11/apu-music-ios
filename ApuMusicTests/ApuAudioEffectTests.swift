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

    /// 回归（审核二轮）：makeTap 用 takeUnretainedValue 取出创建引用时没人平衡
    /// MTAudioProcessingTapCreate 的 +1，每次切预设/路由都漏一个 tap 且其状态
    /// 永不经 unprepare 释放。钉住所有权转移：测试自己 CFRetain 托住对象后，
    /// Swift 引用置 nil 必须让 retain count 恰好降 1（创建引用随 ARC 释放）。
    func testMakeTapTransfersCreationOwnershipToARC() {
        var tap = AudioEffectTapFactory.makeTap(params: params(.studio, .headphone))
        XCTAssertNotNil(tap)
        guard let created = tap else { return }
        let raw = Unmanaged.passUnretained(created).toOpaque()
        _ = CFRetain(raw)
        let before = CFGetRetainCount(raw)
        tap = nil
        let after = CFGetRetainCount(raw)
        CFRelease(raw)
        XCTAssertEqual(after, before - 1, "ARC release must hand back the creation reference (takeRetainedValue)")
    }
}
