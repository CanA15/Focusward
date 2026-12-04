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
}
