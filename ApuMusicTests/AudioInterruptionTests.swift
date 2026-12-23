import AVFoundation
import XCTest
@testable import ApuMusic

final class AudioInterruptionTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_000_000)

    func testShortUnconditionalResumeLimitIsSixtySeconds() {
        XCTAssertEqual(AudioInterruptionPolicy.maxUnconditionalResumeSeconds, 60)
    }

    func testPlayingWithShouldResumeResumes() {
        var policy = AudioInterruptionPolicy()
        policy.began(wasPlaying: true, at: start)
        XCTAssertTrue(policy.ended(at: start.addingTimeInterval(5), options: [.shouldResume]))
        XCTAssertFalse(policy.isInterrupted)
    }

    func testPlayingWithoutShouldResumeResumesWithinThirtySeconds() {
        var policy = AudioInterruptionPolicy()
        policy.began(wasPlaying: true, at: start)
        XCTAssertTrue(policy.pausesFmWatchdog)
        XCTAssertTrue(policy.ended(at: start.addingTimeInterval(30), options: []))
        XCTAssertFalse(policy.pausesFmWatchdog)
    }

    func testPlayingWithoutShouldResumeDoesNotResumeAfterNinetySeconds() {
        var policy = AudioInterruptionPolicy()
        policy.began(wasPlaying: true, at: start)
        XCTAssertFalse(policy.ended(at: start.addingTimeInterval(90), options: []))
    }

    func testPausedBeforeInterruptionDoesNotResume() {
        var policy = AudioInterruptionPolicy()
        policy.began(wasPlaying: false, at: start)
        XCTAssertFalse(policy.ended(at: start.addingTimeInterval(5), options: [.shouldResume]))
    }

    func testUserPauseDuringInterruptionPreventsResume() {
        var policy = AudioInterruptionPolicy()
        policy.began(wasPlaying: true, at: start)
        policy.userPaused()
        XCTAssertFalse(policy.ended(at: start.addingTimeInterval(5), options: [.shouldResume]))
    }

    func testAppSuspendedInterruptionIsIgnored() {
        XCTAssertTrue(AudioInterruptionPolicy.isAppSuspendedInterruption(
            reasonRaw: AVAudioSession.InterruptionReason.appWasSuspended.rawValue))
        XCTAssertFalse(AudioInterruptionPolicy.isAppSuspendedInterruption(reasonRaw: nil))
        XCTAssertFalse(AudioInterruptionPolicy.isAppSuspendedInterruption(reasonRaw: 0))
    }

    func testFMWatchdogIsPausedForWholeInterruption() {
        var policy = AudioInterruptionPolicy()
        policy.began(wasPlaying: true, at: start)
        XCTAssertTrue(policy.pausesFmWatchdog, "FM watchdog must not count interrupted time")
        _ = policy.ended(at: start.addingTimeInterval(10), options: [.shouldResume])
        XCTAssertFalse(policy.pausesFmWatchdog)
    }

    func testRouteChangePolicy() {
        XCTAssertEqual(AudioRouteChangePolicy.action(for: .oldDeviceUnavailable), .pause)
        XCTAssertEqual(AudioRouteChangePolicy.action(for: .newDeviceAvailable), .none)
        XCTAssertEqual(AudioRouteChangePolicy.action(for: .routeConfigurationChange), .retuneEffect)
        XCTAssertFalse(AudioRouteChangePolicy.shouldPause(for: .newDeviceAvailable))
    }

    func testAudioSessionGateConfiguresCategoryOnceButAllowsRepeatedActivation() {
        var gate = AudioSessionGate()
        XCTAssertTrue(gate.beginConfigure())
        XCTAssertFalse(gate.beginConfigure())
        XCTAssertTrue(gate.beginActivate())
        XCTAssertTrue(gate.beginActivate())
        gate.endActivate()
        gate.endActivate()
    }
}
