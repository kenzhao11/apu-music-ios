import AVFoundation
import Foundation
import XCTest
@testable import ApuMusic

/// build21 真机回归（Hark/Pinky 22:50）：build19/20 在真机上 tap 从未挂上——
/// `input.responds(to: Selector(("setAudioTap:")))` 返回 false，apply 直接失败走
/// 直通，Ken 听不出任何音效变化，而此前全部测试都在模拟器/参数层绿过。
/// 这里用本地音频文件真建 AVPlayerItem、挂 tap 并播放，断言 audioMix 真挂上。
final class Build21TapMountTests: XCTestCase {

    /// 写一个 2 秒单声道 PCM16 WAV 到临时目录，返回其 URL。
    private func makeWavFileURL() throws -> URL {
        let sampleRate = 44_100
        let frames = sampleRate * 2
        var data = Data()
        func appendLE32(_ v: UInt32) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 4)) }
        func appendLE16(_ v: UInt16) { var x = v.littleEndian; data.append(Data(bytes: &x, count: 2)) }
        let byteRate = UInt32(sampleRate * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        appendLE32(UInt32(36 + frames * 2))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendLE32(16); appendLE16(1); appendLE16(1)
        appendLE32(UInt32(sampleRate)); appendLE32(byteRate); appendLE16(2); appendLE16(16)
        data.append(contentsOf: Array("data".utf8))
        appendLE32(UInt32(frames * 2))
        for i in 0..<frames {
            let sample = Int16(12000.0 * sin(2.0 * Double.pi * 440.0 * Double(i) / Double(sampleRate)))
            appendLE16(UInt16(bitPattern: sample))
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("build21-tap-test-\(UUID().uuidString).wav")
        try data.write(to: url)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testAudioEffectTapActuallyMountsAndItemPlays() async throws {
        let url = try makeWavFileURL()
        let item = AVPlayerItem(url: url)
        _ = try await item.asset.load(.tracks)
        XCTAssertFalse(item.asset.tracks(withMediaType: .audio).isEmpty, "test fixture must expose an audio track")

        let params = AudioEffectPresets.params(.studio, route: .speaker,
                                               customGainsDB: Array(repeating: 0.0, count: 10))
        let applied = AudioEffectTapFactory.apply(params: params, to: item)

        // 真机 bug 本体：旧实现在这里返回 false（noAudioTapSetter）并直通。
        XCTAssertTrue(applied, "effect tap must mount on a loaded item (applied=true)")
        XCTAssertNotNil(item.audioMix, "audioMix must be set after a successful apply")
        let input = item.audioMix?.inputParameters.first
        XCTAssertNotNil(input, "audioMix must carry the tap input parameters")
        if let input {
            let tap = input.value(forKeyPath: "audioTap")
            XCTAssertNotNil(tap, "input parameters must actually hold the MTAudioProcessingTap")
        }

        let player = AVPlayer(playerItem: item)
        player.volume = 0
        addTeardownBlock { player.pause() }
        player.play()
        var progressed = false
        for _ in 0..<50 {
            try await Task.sleep(for: .milliseconds(100))
            if player.timeControlStatus == .playing, player.currentTime().seconds > 0.05 {
                progressed = true
                break
            }
        }
        XCTAssertTrue(progressed, "item with mounted tap must actually play/process audio")
        if let input {
            if #available(iOS 17.0, *), let mountedTap = input.audioTap {
                XCTAssertGreaterThan(ApuAudioTapProcessedFrames(mountedTap), 0,
                                     "tap process callback must actually run on the mounted tap (frames > 0)")
            } else {
                XCTFail("mounted tap must be readable back from the input parameters")
            }
        }
    }

    /// FM 池子缓存兜底（冷启动接口失败先播缓存池）：存入后能原样读回，
    /// 空存不覆盖已有缓存——保证「全都没有才报错」之前缓存可信。
    func testFmPoolCacheRoundTripsAndEmptySaveKeepsPrevious() throws {
        let defaults = UserDefaults(suiteName: "build21-fmpool-\(UUID().uuidString)")!
        let track = FmPoolTrack(spotifyID: "1", title: "CachedSong", artist: "Singer",
                                album: nil, duration: 200, cover: nil,
                                platform: "netease", sourceID: "src1", tier: nil)
        FmPoolCache.save([track], defaults: defaults)
        XCTAssertEqual(FmPoolCache.load(defaults: defaults)?.first?.title, "CachedSong")
        FmPoolCache.save([], defaults: defaults)
        XCTAssertEqual(FmPoolCache.load(defaults: defaults)?.first?.title, "CachedSong",
                       "empty save must not wipe the cached pool")
    }
}
