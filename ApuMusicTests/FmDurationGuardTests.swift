import XCTest
@testable import ApuMusic

final class FmDurationGuardTests: XCTestCase {
    func testLongTailUsesPoolDurationAndCompletesAtGraceBoundary() {
        XCTAssertEqual(FmDurationGuard.displayDuration(mediaDuration: 480, poolDuration: 240), 240)
        XCTAssertEqual(FmDurationGuard.displayDuration(mediaDuration: 255, poolDuration: 240), 255)
        XCTAssertFalse(FmDurationGuard.shouldComplete(position: 249.9, mediaDuration: 480, poolDuration: 240))
        XCTAssertTrue(FmDurationGuard.shouldComplete(position: 250, mediaDuration: 480, poolDuration: 240))
    }

    func testGenuineLongTrackKeepsMediaDurationAndNormalEnd() {
        XCTAssertEqual(FmDurationGuard.displayDuration(mediaDuration: 480, poolDuration: 480), 480)
        XCTAssertFalse(FmDurationGuard.shouldComplete(position: 479.9, mediaDuration: 480, poolDuration: 480))
    }

    func testMissingPoolDurationKeepsMediaDurationAndNormalEnd() {
        XCTAssertEqual(FmDurationGuard.displayDuration(mediaDuration: 480, poolDuration: nil), 480)
        XCTAssertFalse(FmDurationGuard.shouldComplete(position: 479.9, mediaDuration: 480, poolDuration: nil))
    }
}
