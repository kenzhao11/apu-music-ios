import XCTest
@testable import ApuMusic

/// FM 误跳歌/卡顿修复回归（与网页 fm.js 对齐）：
/// 没声看门狗 15 秒且从 AVPlayerItem 创建后起算、加载进度增长就重置；
/// 预取/已建 item 有效期 10 分钟；系统自动缓冲；只有真失败才上报 fm/fail。
final class FmPlaybackRobustnessTests: XCTestCase {
    func testNoSoundWatchdogIsFifteenSecondsFromItemCreation() throws {
        XCTAssertEqual(FmPlaybackPolicy.soundWatchdogSeconds, 15, accuracy: 0.001)
        let t0 = ContinuousClock.now
        var tracker = FmWatchdogTracker(now: t0, loadedSeconds: 0)
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(14.9))))
        XCTAssertTrue(tracker.isExpired(at: t0.advanced(by: .seconds(15))))
    }

    func testLoadedTimeRangesGrowthResetsWatchdogInsteadOfSkipping() throws {
        let t0 = ContinuousClock.now
        var tracker = FmWatchdogTracker(now: t0, loadedSeconds: 10)
        // Data keeps arriving at 10s and 20s: each growth pushes the deadline.
        XCTAssertTrue(tracker.recordLoaded(12, at: t0.advanced(by: .seconds(10))))
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(24.9))))
        XCTAssertTrue(tracker.recordLoaded(18, at: t0.advanced(by: .seconds(20))))
        XCTAssertFalse(tracker.isExpired(at: t0.advanced(by: .seconds(34.9))))
        XCTAssertTrue(tracker.isExpired(at: t0.advanced(by: .seconds(35))))
        // No growth does not reset.
        XCTAssertFalse(tracker.recordLoaded(18, at: t0.advanced(by: .seconds(36))))
        XCTAssertTrue(tracker.isExpired(at: t0.advanced(by: .seconds(36))))
    }

    func testPrefetchAndPrimedItemTTLIsTenMinutes() {
        XCTAssertEqual(FmPlaybackPolicy.prefetchTTL, .seconds(600))
    }

    func testBufferConfigLetsSystemBufferAndSendUries() {
        XCTAssertEqual(FmPlaybackPolicy.preferredForwardBufferDuration, 0, accuracy: 0.001)
        XCTAssertTrue(FmPlaybackPolicy.automaticallyWaitsToMinimizeStalling)
    }

    func testOnlyRealFailuresAreReportedToFmFail() {
        // 真失败：解析报错、audio error 事件、HTTP 4xx/5xx。
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.resolveError))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.audioError))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.httpStatus(404)))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportFmFailure(.httpStatus(503)))
        // 慢、缓冲、超时不上报，避免好歌被踢出池子。
        XCTAssertFalse(FmPlaybackPolicy.shouldReportFmFailure(.timeout))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportFmFailure(.bufferStall))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportFmFailure(.noSoundWatchdog))
    }

    func testItemErrorClassificationSkipsTimeoutsButReportsHttp4xx5xx() {
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(URLError(.timedOut)))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(URLError(.networkConnectionLost)))
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(URLError(.cannotConnectToHost)))
        XCTAssertTrue(FmPlaybackPolicy.shouldReportItemFailure(URLError(.badServerResponse)))
        let http503 = NSError(domain: "ApuMusicTest", code: 1, userInfo: ["HTTPStatusCode": 503])
        XCTAssertTrue(FmPlaybackPolicy.shouldReportItemFailure(http503))
        let timeout = PlaybackError.unavailable("读取音频超时。")
        XCTAssertFalse(FmPlaybackPolicy.shouldReportItemFailure(timeout))
    }
}
