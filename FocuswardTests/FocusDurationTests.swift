import XCTest

@testable import Focusward

final class FocusDurationTests: XCTestCase {
    func testCreatesCustomDurationsFromHoursAndMinutes() {
        XCTAssertEqual(FocusDuration.totalMinutes(hours: 4, minutes: 0), 240)
        XCTAssertEqual(FocusDuration.totalMinutes(hours: 6, minutes: 35), 395)
    }

    func testClampsCustomDurationToThirtyDays() {
        XCTAssertEqual(FocusDuration.totalMinutes(hours: -1, minutes: -5), 0)
        XCTAssertEqual(
            FocusDuration.totalMinutes(hours: 900, minutes: 45),
            FocusDuration.maximumHours * 60
        )
    }

    func testFormatsCountdownsDurationsAndCounts() {
        XCTAssertEqual(countdownText(seconds: -5), "00:00")
        XCTAssertEqual(countdownText(seconds: 95), "01:35")
        XCTAssertEqual(countdownText(seconds: 3_661), "1:01:01")
        XCTAssertEqual(countdownText(seconds: 90_061), "1d 01:01:01")

        XCTAssertEqual(shortDurationText(minutes: 25), "25m")
        XCTAssertEqual(shortDurationText(minutes: 60), "1h")
        XCTAssertEqual(shortDurationText(minutes: 90), "1h 30m")

        XCTAssertEqual(countText(1, singular: "website"), "1 website")
        XCTAssertEqual(countText(3, singular: "website"), "3 websites")
    }

    func testUnlockFrictionDelayCasesAndDurations() {
        XCTAssertEqual(UnlockFrictionDelay.allCases.map(\.rawValue), [15, 30, 60])
        XCTAssertEqual(UnlockFrictionDelay.fifteen.seconds, 15)
        XCTAssertEqual(UnlockFrictionDelay.thirty.seconds, 30)
        XCTAssertEqual(UnlockFrictionDelay.sixty.seconds, 60)
    }

    func testHoldProgressTrackerCompletesDeterministicallyAndNeverFalselyAborts() {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        var tracker = HoldProgressTracker(duration: 15)

        XCTAssertEqual(tracker.tick(at: start), .idle)

        tracker.begin(at: start)
        // Slight backward clock jitter still stays clamped at 15s (never 16s).
        XCTAssertEqual(
            tracker.tick(at: start.addingTimeInterval(-0.01)),
            .holding(progress: 0, secondsLeft: 15)
        )
        XCTAssertEqual(
            tracker.tick(at: start.addingTimeInterval(7.5)),
            .holding(progress: 0.5, secondsLeft: 8)
        )
        XCTAssertEqual(
            tracker.tick(at: start.addingTimeInterval(15.0)),
            .completed
        )
        XCTAssertFalse(tracker.isHolding)
        // Releasing mouse after completion never counts as an abort.
        XCTAssertEqual(tracker.release(at: start.addingTimeInterval(15.2)), .ignored)

        // Short accidental taps and brief slips (< 15% of hold, minimum 1.5s) are ignored.
        tracker.begin(at: start)
        XCTAssertEqual(tracker.release(at: start.addingTimeInterval(0.2)), .ignored)
        tracker.begin(at: start)
        XCTAssertEqual(tracker.release(at: start.addingTimeInterval(2.0)), .ignored)

        // Releasing mid-hold records an abort (Stayed blocked).
        tracker.begin(at: start)
        XCTAssertEqual(tracker.release(at: start.addingTimeInterval(3.0)), .aborted)

        // Short 5s break hold still uses the 1.5s floor.
        var breakTracker = HoldProgressTracker(duration: 5)
        breakTracker.begin(at: start)
        XCTAssertEqual(breakTracker.release(at: start.addingTimeInterval(1.0)), .ignored)
        breakTracker.begin(at: start)
        XCTAssertEqual(breakTracker.release(at: start.addingTimeInterval(1.6)), .aborted)
    }
}
