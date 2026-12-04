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

    func testFormatsDurationLabels() {
        XCTAssertEqual(FocusDuration.label(totalMinutes: 25), "25 min")
        XCTAssertEqual(FocusDuration.label(totalMinutes: 60), "1 hour")
        XCTAssertEqual(FocusDuration.label(totalMinutes: 270), "4 hours 30 min")
        XCTAssertEqual(FocusDuration.label(totalMinutes: 1_500), "1 day 1 hour")
        XCTAssertEqual(FocusDuration.label(totalMinutes: 43_200), "30 days")
    }

    func testFormatsSessionLengthPresetLabels() {
        XCTAssertEqual(FocusDuration.compactLabel(totalMinutes: 25), "25 min")
        XCTAssertEqual(FocusDuration.compactLabel(totalMinutes: 60), "1 hr")
        XCTAssertEqual(FocusDuration.compactLabel(totalMinutes: 240), "4 hr")
        XCTAssertEqual(FocusDuration.compactLabel(totalMinutes: 90), "1 hr 30 min")
        XCTAssertEqual(FocusDuration.presetChipLabel(totalMinutes: 25), "25 min")
        XCTAssertEqual(FocusDuration.presetChipLabel(totalMinutes: 90), "90 min")
        XCTAssertEqual(FocusDuration.presetChipLabel(totalMinutes: 120), "2 hrs")
    }

    func testUnlockFrictionDelayCasesAndLabels() {
        XCTAssertEqual(UnlockFrictionDelay.allCases.map(\.rawValue), [15, 30, 60])
        XCTAssertEqual(UnlockFrictionDelay.fifteen.label, "15s")
        XCTAssertEqual(UnlockFrictionDelay.thirty.seconds, 30)
        XCTAssertEqual(UnlockFrictionDelay.sixty.label, "60s")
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

        // Short accidental tap (< 0.5s) is ignored.
        tracker.begin(at: start)
        XCTAssertEqual(tracker.release(at: start.addingTimeInterval(0.2)), .ignored)

        // Releasing mid-hold records an abort (Friction Save).
        tracker.begin(at: start)
        XCTAssertEqual(tracker.release(at: start.addingTimeInterval(3.0)), .aborted)
    }
}
