import XCTest
@testable import ApuMusic

final class AudioInterruptionTests: XCTestCase {
    func testResumesAfterNavigationOrOtherAppInterruptionWhenWasPlaying() {
        var state = AudioInterruptionState()
        state.began(wasPlaying: true)
        // Navigation prompts / other apps may end without .shouldResume; we still resume.
        XCTAssertTrue(state.ended(shouldResumeOption: false))
        XCTAssertFalse(state.interrupted)
        XCTAssertFalse(state.shouldResume)
    }

    func testDoesNotResumeWhenNotPlayingBeforeInterruption() {
        var state = AudioInterruptionState()
        state.began(wasPlaying: false)
        XCTAssertFalse(state.ended(shouldResumeOption: true))
    }

    func testDoesNotResumeAfterUserPausesDuringInterruption() {
        var state = AudioInterruptionState()
        state.began(wasPlaying: true)
        state.userPaused()
        XCTAssertFalse(state.ended(shouldResumeOption: true))
    }

    func testDuplicateBeganKeepsOriginalIntent() {
        var state = AudioInterruptionState()
        state.began(wasPlaying: true)
        state.began(wasPlaying: false)
        XCTAssertTrue(state.ended())
    }

    func testEndedWithoutBeganIsNoop() {
        var state = AudioInterruptionState()
        XCTAssertFalse(state.ended(shouldResumeOption: true))
    }
}
