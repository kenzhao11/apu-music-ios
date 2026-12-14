import XCTest
@testable import ApuMusic

/// build22：流量（贵连接）下自动降到 320k。
/// 判定：NWPathMonitor 的 isExpensive 或 usesInterfaceType(.cellular) 即算流量。
/// 封顶只在每次解析时评估，不打断正在播的歌；已预取的高于 320k 的下一首
/// 在切到流量时丢弃、重新按 320k 预取；切回 Wi-Fi 后下一首恢复。
final class CellularQualityTests: XCTestCase {

    // MARK: - 流量判定

    func testExpensivePathCountsAsCellular() {
        XCTAssertTrue(CellularQualityPolicy.isExpensive(isExpensive: true, usesCellular: false))
        XCTAssertTrue(CellularQualityPolicy.isExpensive(isExpensive: false, usesCellular: true))
        XCTAssertFalse(CellularQualityPolicy.isExpensive(isExpensive: false, usesCellular: false))
    }

    // MARK: - 码率封顶

    func testCellularCapLowersLosslessAndHiresToHigh() {
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .lossless, expensive: true, pref: .cap320), .high)
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .hires, expensive: true, pref: .cap320), .high)
    }

    func testCellularCapKeepsTiersAtOrBelow320Unchanged() {
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .high, expensive: true, pref: .cap320), .high)
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .standard, expensive: true, pref: .cap320), .standard)
    }

    func testWifiAlwaysUsesRequestedQuality() {
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .lossless, expensive: false, pref: .cap320), .lossless)
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .hires, expensive: false, pref: .cap320), .hires)
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .standard, expensive: false, pref: .cap320), .standard)
    }

    func testFollowWifiPreferenceIgnoresExpensiveNetwork() {
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .lossless, expensive: true, pref: .followWifi), .lossless)
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .hires, expensive: true, pref: .followWifi), .hires)
    }

    /// 封顶按次评估、从不锁存：切回 Wi-Fi 后下一首恢复用户档位。
    func testSwitchingBackToWifiRestoresRequestedQualityForNextTrack() {
        XCTAssertEqual(CellularQualityPolicy.effectiveQuality(requested: .lossless, expensive: false, pref: .cap320), .lossless)
    }

    // MARK: - 预取丢弃

    func testPrefetchedAbove320DiscardedOnlyWhenCappedOnExpensive() {
        XCTAssertTrue(CellularQualityPolicy.shouldDiscardPrefetched(quality: .lossless, bitrate: nil, expensive: true, pref: .cap320))
        XCTAssertTrue(CellularQualityPolicy.shouldDiscardPrefetched(quality: .hires, bitrate: nil, expensive: true, pref: .cap320))
        XCTAssertTrue(CellularQualityPolicy.shouldDiscardPrefetched(quality: .high, bitrate: 900_000, expensive: true, pref: .cap320))
        XCTAssertFalse(CellularQualityPolicy.shouldDiscardPrefetched(quality: .high, bitrate: 320_000, expensive: true, pref: .cap320))
        XCTAssertFalse(CellularQualityPolicy.shouldDiscardPrefetched(quality: .standard, bitrate: 128_000, expensive: true, pref: .cap320))
        XCTAssertFalse(CellularQualityPolicy.shouldDiscardPrefetched(quality: .lossless, bitrate: nil, expensive: false, pref: .cap320), "Wi-Fi 下保留无损预取")
        XCTAssertFalse(CellularQualityPolicy.shouldDiscardPrefetched(quality: .lossless, bitrate: nil, expensive: true, pref: .followWifi), "跟随 Wi-Fi 时保留无损预取")
    }

    // MARK: - 日志口径

    func testLogLineShowsNetworkCapRequestedActual() {
        XCTAssertEqual(
            CellularQualityPolicy.logLine(requested: .lossless, expensive: true, pref: .cap320),
            "quality network=cellular cap=320k requested=lossless actual=high")
        XCTAssertEqual(
            CellularQualityPolicy.logLine(requested: .lossless, expensive: false, pref: .cap320),
            "quality network=wifi cap=none requested=lossless actual=lossless")
        XCTAssertEqual(
            CellularQualityPolicy.logLine(requested: .lossless, expensive: true, pref: .followWifi),
            "quality network=cellular cap=none requested=lossless actual=lossless")
        XCTAssertEqual(
            CellularQualityPolicy.logLine(requested: .standard, expensive: true, pref: .cap320),
            "quality network=cellular cap=320k requested=standard actual=standard")
    }

    // MARK: - 偏好默认值

    func testCellularPreferenceDefaultsToCap320AndToleratesGarbage() {
        XCTAssertEqual(CellularQualityPreference(rawValue: "garbage") ?? .cap320, .cap320)
        XCTAssertEqual(CellularQualityPreference(rawValue: "cap320"), .cap320)
        XCTAssertEqual(CellularQualityPreference(rawValue: "follow_wifi"), .followWifi)
        XCTAssertEqual(AudioPreferences.cellularQualityDefault, .cap320)
    }
}
