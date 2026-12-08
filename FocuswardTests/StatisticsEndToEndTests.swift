import AppKit
import SwiftUI
import XCTest

@testable import Focusward

@MainActor
final class StatisticsEndToEndTests: XCTestCase {
    func testEndToEndSessionLifecyclePersistenceAndTimeframeConsistency() async throws {
        let clock = TestClock(try gmtDate(2026, 11, 20, 10, 0))
        let store = try SessionStore(defaults: makeDefaults())
        let browsers = StubBrowsers(urls: ["https://www.youtube.com/watch?v=abc"])
        let model = FocuswardModel(
            store: store,
            browserAutomation: browsers,
            monitorsBrowsersAutomatically: false,
            now: { clock.date },
            calendar: gmtCalendar
        )

        model.addSessionSite("youtube.com")
        model.addSessionSite("reddit.com")

        // Nov 20 (30-day window) and Dec 1 (prior 7-day comparison window): 1h completed sessions.
        await runSession(model: model, hours: 1, minutes: 0, monitor: true, clock: clock)
        clock.date = try gmtDate(2026, 12, 1, 9, 0)
        await runSession(model: model, hours: 1, minutes: 0, monitor: false, clock: clock)

        // Dec 6 (7-day window): ended early after 1m 45s.
        clock.date = try gmtDate(2026, 12, 6, 14, 0)
        model.selectDuration(.preset(25))
        model.startSession()
        model.recordFrictionSave()
        clock.date = clock.date.addingTimeInterval(105)
        model.endSessionEarly()

        // Dec 8 (Today): 25m crossing 16:00 at :30s, then 45m active with 10m awake + 20m sleep + 45s awake.
        clock.date = try gmtDate(2026, 12, 8, 15, 40).addingTimeInterval(30)
        await runSession(model: model, hours: 0, minutes: 25, monitor: true, clock: clock)

        clock.date = try gmtDate(2026, 12, 8, 17, 30)
        model.selectDuration(.preset(45))
        model.startSession()
        clock.date = clock.date.addingTimeInterval(10 * 60)
        model.handleSystemSleep(at: clock.date)
        clock.date = clock.date.addingTimeInterval(20 * 60)
        model.handleSystemWake(at: clock.date)
        clock.date = clock.date.addingTimeInterval(45)

        XCTAssertEqual(model.sessionFocusedSeconds(at: clock.date), 645)
        XCTAssertEqual(
            FocusStatistics.formatFocusDuration(TimeInterval(model.sessionFocusedSeconds(at: clock.date))),
            "10m 45s"
        )
        assertTimeframeSummariesMatch(model: model, at: clock.date)

        // End early, relaunch from the same store, and verify persisted numbers and clock format match.
        model.endSessionEarly()
        let relaunched = FocuswardModel(
            store: store,
            browserAutomation: StubBrowsers(urls: []),
            monitorsBrowsersAutomatically: false,
            now: { clock.date },
            calendar: gmtCalendar
        )
        XCTAssertEqual(relaunched.statisticsClockFormat, .twentyFourHour)
        let expected: [(StatisticsTimeframe, TimeInterval)] = [
            (.today, 2_145), (.sevenDays, 2_250), (.thirtyDays, 9_450),
        ]
        for (timeframe, seconds) in expected {
            XCTAssertEqual(
                relaunched.statisticsSummary(for: timeframe, at: clock.date).totalFocusSeconds,
                seconds,
                accuracy: 0.1
            )
        }
    }

    private func runSession(
        model: FocuswardModel,
        hours: Int,
        minutes: Int,
        monitor: Bool,
        clock: TestClock
    ) async {
        model.setCustomDuration(hours: hours, minutes: minutes)
        model.startSession()
        if monitor {
            await model.monitorBrowsers(at: clock.date)
        }
        clock.date = clock.date.addingTimeInterval(TimeInterval((hours * 60 + minutes) * 60))
        model.completeSessionIfExpired(at: clock.date)
    }

    private func assertTimeframeSummariesMatch(model: FocuswardModel, at currentTime: Date) {
        // Today: 25m + 10m 45s = 35m 45s (2145s). Buckets: 12 PM–4 PM = 19m 30s, 4 PM–8 PM = 16m 15s.
        let today = model.statisticsSummary(for: .today, at: currentTime, calendar: gmtCalendar)
        XCTAssertEqual(today.dateRangeLabel, "Tue, Dec 8")
        XCTAssertEqual(today.totalFocusSeconds, 2_145, accuracy: 0.1)
        XCTAssertEqual(FocusStatistics.formatFocusDuration(today.totalFocusSeconds), "35m 45s")
        XCTAssertEqual(today.bars.reduce(0) { $0 + $1.seconds }, today.totalFocusSeconds, accuracy: 0.1)
        XCTAssertEqual(today.bars[3].axisLabel, "12 PM–4 PM")
        XCTAssertEqual(today.bars[3].valueLabel, "19m 30s")
        XCTAssertEqual(today.bars[4].axisLabel, "4 PM–8 PM")
        XCTAssertEqual(today.bars[4].valueLabel, "16m 15s")
        XCTAssertTrue(today.bars[3].isPeak)
        XCTAssertEqual(today.completedSessions, 1)
        XCTAssertTrue(today.hasActiveSession)
        XCTAssertEqual(today.totalBlockedAttempts, 1)

        // 24h clock format uses explicit 24h from-to ranges with identical totals.
        model.setStatisticsClockFormat(.twentyFourHour)
        let today24 = model.statisticsSummary(for: .today, at: currentTime, calendar: gmtCalendar)
        XCTAssertEqual(today24.bars[3].axisLabel, "12:00–16:00")
        XCTAssertEqual(today24.bars[4].axisLabel, "16:00–20:00")
        XCTAssertEqual(today24.totalFocusSeconds, today.totalFocusSeconds, accuracy: 0.1)

        // 7-Day (Dec 2 – Dec 8): Dec 6 (1m 45s) + Dec 8 (35m 45s) = 37m 30s (2250s).
        let week = model.statisticsSummary(for: .sevenDays, at: currentTime, calendar: gmtCalendar)
        XCTAssertEqual(week.dateRangeLabel, "Dec 2 – Dec 8")
        XCTAssertEqual(week.totalFocusSeconds, 2_250, accuracy: 0.1)
        XCTAssertEqual(FocusStatistics.formatFocusDuration(week.totalFocusSeconds), "37m 30s")
        XCTAssertEqual(week.bars.reduce(0) { $0 + $1.seconds }, week.totalFocusSeconds, accuracy: 0.1)
        XCTAssertEqual(week.bars[4].tooltipLabel, "Sun, Dec 6")
        XCTAssertEqual(week.bars[4].valueLabel, "1m 45s")
        XCTAssertEqual(week.bars[6].tooltipLabel, "Tue, Dec 8")
        XCTAssertEqual(week.bars[6].valueLabel, "35m 45s")
        XCTAssertTrue(week.bars[6].isPeak)
        XCTAssertEqual(week.frictionSaves, 1)
        XCTAssertEqual(week.totalBlockedAttempts, 1)

        // 30-Day (Nov 9 – Dec 8): Nov 20 (1h) + Dec 1 (1h) + Dec 6 (1m 45s) + Dec 8 (35m 45s) = 2h 37m.
        let month = model.statisticsSummary(for: .thirtyDays, at: currentTime, calendar: gmtCalendar)
        XCTAssertEqual(month.dateRangeLabel, "Nov 9 – Dec 8")
        XCTAssertEqual(month.totalFocusSeconds, 9_450, accuracy: 0.1)
        XCTAssertEqual(FocusStatistics.formatFocusDuration(month.totalFocusSeconds), "2h 37m")
        XCTAssertEqual(month.bars.reduce(0) { $0 + $1.seconds }, month.totalFocusSeconds, accuracy: 0.1)
        XCTAssertEqual(
            month.bars.filter(\.showsAxisLabel).map(\.axisLabel),
            ["Nov 9", "Nov 16", "Nov 23", "Nov 30", "Dec 8"]
        )
        XCTAssertEqual(month.bars.first(where: \.isPeak)?.tooltipLabel, "Dec 1")
        XCTAssertEqual(month.bars.first(where: \.isPeak)?.valueLabel, "1h")
        XCTAssertEqual(month.totalBlockedAttempts, 2)
    }

    func testStatisticsViewAndFocusSessionViewRenderCleanlyAndLabelsFitMinWindow() throws {
        var currentTime = try gmtDate(2026, 12, 8, 16, 10)
        let store = try SessionStore(defaults: makeDefaults())
        let model = FocuswardModel(
            store: store,
            browserAutomation: StubBrowsers(urls: []),
            monitorsBrowsersAutomatically: false,
            now: { currentTime },
            calendar: gmtCalendar
        )

        model.addSessionSite("youtube.com")
        model.selectDuration(.preset(25))
        model.startSession()
        currentTime = currentTime.addingTimeInterval(45)

        // Verify all Today from-to axis labels and sub-hour duration labels fit inside minimum-window bar slots.
        // Minimum window: 860pt - 212pt sidebar - 1pt divider - 56pt page padding - 32pt card padding = 559pt.
        // 6 Today bars with 10pt spacing -> 84.8pt per slot; 7 week bars -> 71.2pt per slot.
        let regularFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let semiboldFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        for format in StatisticsClockFormat.allCases {
            for label in format.todayBucketAxisLabels {
                let width = (label as NSString).size(withAttributes: [.font: regularFont]).width
                XCTAssertLessThan(width, 82, "Today axis label '\(label)' exceeds minimum-window bar slot")
            }
        }
        for sample in ["45s", "19m 30s", "59m 59s", "12h 45m", "23h 59m"] {
            let width = (sample as NSString).size(withAttributes: [.font: semiboldFont]).width
            XCTAssertLessThan(width, 68, "Duration label '\(sample)' exceeds minimum-window 7-day bar slot")
        }

        // Render StatisticsView and FocusSessionView in both Light and Dark appearances at minimum and default widths.
        let sizes = [NSSize(width: 647, height: 620), NSSize(width: 807, height: 740)]
        let appearances: [NSAppearance.Name] = [.aqua, .darkAqua]
        for appearanceName in appearances {
            for size in sizes {
                let statsHost = NSHostingView(rootView: StatisticsView().environment(model))
                statsHost.appearance = NSAppearance(named: appearanceName)
                statsHost.frame = NSRect(origin: .zero, size: size)
                statsHost.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(statsHost.fittingSize.height, 0)

                let sessionHost = NSHostingView(rootView: FocusSessionView().environment(model))
                sessionHost.appearance = NSAppearance(named: appearanceName)
                sessionHost.frame = NSRect(origin: .zero, size: size)
                sessionHost.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(sessionHost.fittingSize.height, 0)
            }
        }
    }
}

private final class TestClock {
    var date: Date

    init(_ date: Date) {
        self.date = date
    }
}

private actor StubBrowsers: BrowserTabAutomation {
    private let tabs: [BrowserTabSnapshot]

    init(urls: [String]) {
        tabs = urls.enumerated().map { index, url in
            BrowserTabSnapshot(browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: index + 1), url: url)
        }
    }

    func scan() -> BrowserScanResult {
        BrowserScanResult(tabs: tabs, errors: [])
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool {
        true
    }
}
