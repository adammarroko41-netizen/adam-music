import XCTest
@testable import AdamMusic

final class SleepTimerTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    func testEachAllowedDurationExpiresExactlyAtItsEnd() {
        for minutes in [15, 30, 45, 60] {
            var timer = SleepTimer()
            XCTAssertTrue(timer.start(minutes: minutes, now: t0))
            let length = TimeInterval(minutes * 60)
            XCTAssertEqual(timer.remaining(at: t0), length)
            XCTAssertFalse(timer.isExpired(at: t0.addingTimeInterval(length - 0.001)))
            XCTAssertTrue(timer.isExpired(at: t0.addingTimeInterval(length)))
        }
    }

    func testOtherDurationsAreRejected() {
        for minutes in [0, -15, 10, 20, 90] {
            var timer = SleepTimer()
            XCTAssertFalse(timer.start(minutes: minutes, now: t0))
            XCTAssertFalse(timer.isActive)
        }
    }

    func testCancel() {
        var timer = SleepTimer()
        timer.start(minutes: 15, now: t0)
        timer.cancel()
        XCTAssertFalse(timer.isActive)
        XCTAssertNil(timer.remaining(at: t0))
        XCTAssertFalse(timer.isExpired(at: t0.addingTimeInterval(10_000)))
    }

    func testRemainingNeverNegative() {
        var timer = SleepTimer()
        timer.start(minutes: 15, now: t0)
        XCTAssertEqual(timer.remaining(at: t0.addingTimeInterval(99_999)), 0)
    }

    func testRestartReplacesEndDate() {
        var timer = SleepTimer()
        timer.start(minutes: 60, now: t0)
        timer.start(minutes: 15, now: t0)
        XCTAssertEqual(timer.remaining(at: t0), 15 * 60)
    }

    func testInvalidStartKeepsRunningTimer() {
        var timer = SleepTimer()
        timer.start(minutes: 30, now: t0)
        timer.start(minutes: 7, now: t0)
        XCTAssertEqual(timer.remaining(at: t0), 30 * 60)
    }
}
