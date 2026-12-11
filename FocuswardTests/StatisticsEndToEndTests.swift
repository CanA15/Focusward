import AppKit
import SwiftUI
import XCTest

@testable import Focusward

@MainActor
final class StatisticsEndToEndTests: XCTestCase {
    func testTimeOnWebsitesAcrossDaysTimeframesAndRelaunch() async throws {
        let clock = TestClock(try gmtDate(2026, 11, 20, 10, 0))
        let store = try SessionStore(defaults: makeDefaults())
        let browsers = StubBrowsers()
        let usage = StubUsage()
        let model = makeModel(store: store, browsers: browsers, usage: usage, clock: clock)

        model.addSessionSite("youtube.com")
        model.addSessionSite("reddit.com")
        model.addDailySite("instagram.com")

        // Nov 20 (30 days only): 1h on youtube.com. Dec 1 (the week before): 1h on reddit.com.
        await browse("https://www.youtube.com/watch?v=1", minutes: 60, model: model, browsers: browsers, clock: clock)
        await browse(nil, minutes: 1, model: model, browsers: browsers, clock: clock)
        clock.date = try gmtDate(2026, 12, 1, 9, 0)
        await browse("https://reddit.com/r/swift", minutes: 60, model: model, browsers: browsers, clock: clock)
        await browse(nil, minutes: 1, model: model, browsers: browsers, clock: clock)

        // Dec 6: 20m on instagram.com, then straight to youtube.com for 10m.
        clock.date = try gmtDate(2026, 12, 6, 14, 0)
        await browse("https://instagram.com/", minutes: 20, model: model, browsers: browsers, clock: clock)
        await browse("https://youtube.com/", minutes: 10, model: model, browsers: browsers, clock: clock)
        await browse(nil, minutes: 1, model: model, browsers: browsers, clock: clock)

        // Dec 8 (Today): 20m on youtube.com across 4 PM, then time that doesn't count: idle, another app, and an
        // unlisted website. Then 5m back on m.youtube.com, more than a minute later, so a second visit.
        clock.date = try gmtDate(2026, 12, 8, 15, 50)
        await browse("https://youtube.com/", minutes: 20, model: model, browsers: browsers, clock: clock)
        await browse(nil, minutes: 1, model: model, browsers: browsers, clock: clock)
        usage.isActive = false
        await browse("https://youtube.com/", minutes: 2, model: model, browsers: browsers, clock: clock)
        usage.isActive = true
        usage.browser = nil
        await browse("https://youtube.com/", minutes: 1, model: model, browsers: browsers, clock: clock)
        usage.browser = .chrome
        await browse("https://news.example.com/", minutes: 1, model: model, browsers: browsers, clock: clock)
        await browse("https://m.youtube.com/", minutes: 5, model: model, browsers: browsers, clock: clock)
        await browse(nil, minutes: 1, model: model, browsers: browsers, clock: clock)
        XCTAssertEqual(clock.date, try gmtDate(2026, 12, 8, 16, 21))

        // One blocked visit during a Block Session.
        model.startSession()
        await browsers.setTabs(["https://youtube.com/"])
        await model.monitorBrowsers(at: clock.date)
        await browsers.setTabs([])
        model.endSessionEarly()

        assertTimeframeSummaries(model: model, at: clock.date)

        // Relaunch from the same store: the numbers and the clock format are kept.
        model.setStatisticsClockFormat(.twentyFourHour)
        let relaunched = makeModel(store: store, browsers: StubBrowsers(), usage: StubUsage(), clock: clock)
        XCTAssertEqual(relaunched.statisticsClockFormat, .twentyFourHour)
        for timeframe in StatisticsTimeframe.allCases {
            let before = model.statisticsSummary(for: timeframe, at: clock.date)
            let after = relaunched.statisticsSummary(for: timeframe, at: clock.date)
            XCTAssertEqual(after.totalSeconds, before.totalSeconds, accuracy: 0.1)
            XCTAssertEqual(after.websites, before.websites)
            XCTAssertEqual(after.totalBlockedAttempts, 1)
        }
    }

    private func assertTimeframeSummaries(model: FocuswardModel, at now: Date) {
        // 16:21 is 68.125% of the day. The average counts 6 whole days plus that part of today.
        let partOfToday: TimeInterval = (16 * 3_600 + 21 * 60) / 86_400
        let elapsedDays: TimeInterval = 6 + partOfToday

        // Today: youtube.com 25m in two visits, split 10m at 3 PM and 15m at 4 PM (still counting).
        let today = model.statisticsSummary(for: .today, at: now)
        XCTAssertEqual(today.dateRangeLabel, "Tue, Dec 8")
        XCTAssertEqual(today.totalSeconds, 25 * 60, accuracy: 0.1)
        XCTAssertEqual(today.websites.map(\.domain), ["youtube.com"])
        XCTAssertEqual(today.websites.map(\.visits), [2])
        XCTAssertEqual(today.bars[15].totalSeconds, 10 * 60, accuracy: 0.1)
        XCTAssertEqual(today.bars[16].totalSeconds, 15 * 60, accuracy: 0.1)
        XCTAssertTrue(today.bars[16].isPartial)
        XCTAssertEqual(today.peakBar?.tooltipLabel, "3 PM – 4 PM")
        XCTAssertEqual(StatisticsCopy.timeDetail(for: today), "So far · most on youtube.com")
        XCTAssertEqual(today.dailyAverageSeconds, 55 * 60 / elapsedDays, accuracy: 0.1)
        XCTAssertEqual(today.totalBlockedAttempts, 1)

        // 7 Days (Dec 2 – Dec 8): Dec 6 30m + Dec 8 25m = 55m. The week before held 1h on Dec 1, its last day,
        // which counts for 68.125% of its time: (55m − 40m 52.5s) / 40m 52.5s = +35%.
        let week = model.statisticsSummary(for: .sevenDays, at: now)
        XCTAssertEqual(week.dateRangeLabel, "Dec 2 – Dec 8")
        XCTAssertEqual(week.totalSeconds, 55 * 60, accuracy: 0.1)
        XCTAssertEqual(week.websites.map(\.domain), ["youtube.com", "instagram.com"])
        XCTAssertEqual(week.websites.map(\.seconds), [35 * 60, 20 * 60])
        XCTAssertEqual(week.websites.map(\.visits), [3, 1])
        XCTAssertEqual(week.trendPercent, 35)
        XCTAssertEqual(StatisticsCopy.timeDetail(for: week), "+35% vs last week")
        XCTAssertEqual(week.peakBar?.tooltipLabel, "Sun, Dec 6")
        XCTAssertEqual(week.bars.reduce(0) { $0 + $1.totalSeconds }, week.totalSeconds, accuracy: 0.1)
        XCTAssertEqual(StatisticsCopy.barValue(week.bars[6], preview: nil), "25m so far")

        // 30 Days (Nov 9 – Dec 8): also Nov 20 and Dec 1, 1h each. They tie, so the later one is the peak.
        let month = model.statisticsSummary(for: .thirtyDays, at: now)
        XCTAssertEqual(month.dateRangeLabel, "Nov 9 – Dec 8")
        XCTAssertEqual(month.totalSeconds, 175 * 60, accuracy: 0.1)
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(month.totalSeconds), "2h 55m")
        XCTAssertEqual(month.websites.map(\.domain), ["youtube.com", "reddit.com", "instagram.com"])
        XCTAssertEqual(month.websites.map(\.visits), [4, 1, 1])
        XCTAssertNil(month.trendPercent)
        XCTAssertEqual(month.peakBar?.tooltipLabel, "Dec 1")
        XCTAssertEqual(month.dailyAverageSeconds, 175 * 60 / (elapsedDays + 23), accuracy: 0.1)
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: month, hoveredBar: nil, preview: month.websites[1]),
            "1h · 34% of your time"
        )
    }

    func testStatisticsViewRendersAndLabelsFitTheMinimumWindow() async throws {
        let clock = TestClock(try gmtDate(2026, 12, 8, 16, 10))
        let browsers = StubBrowsers()
        let model = makeModel(
            store: try SessionStore(defaults: makeDefaults()), browsers: browsers, usage: StubUsage(), clock: clock)
        model.addSessionSite("youtube.com")
        await browse("https://youtube.com/", minutes: 2, model: model, browsers: browsers, clock: clock)

        // Minimum window: 860pt - 212pt sidebar - 1pt divider - 56pt page padding - 32pt card padding = 559pt.
        // 7 day bars with 10pt gaps leave 71.3pt each. A value label may spill into the gaps beside it, which
        // still leaves room before the next bar's label.
        let semibold = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        for sample in ["59m", "12h 45m", "9h 59m so far"] {
            let width = (sample as NSString).size(withAttributes: [.font: semibold]).width
            XCTAssertLessThan(width, 81, "Value label '\(sample)' is wider than a minimum-window 7-day bar and its gap")
        }
        // Today's hour labels show every 6th hour, so each has six 19.5pt hour slots.
        let regular = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        for format in StatisticsClockFormat.allCases {
            for hour in stride(from: 0, to: 24, by: 6) {
                let width = (format.hourLabel(hour) as NSString).size(withAttributes: [.font: regular]).width
                XCTAssertLessThan(width, 110)
            }
        }

        let sizes = [NSSize(width: 647, height: 620), NSSize(width: 807, height: 740)]
        for appearanceName: NSAppearance.Name in [.aqua, .darkAqua] {
            for size in sizes {
                let statsHost = NSHostingView(rootView: StatisticsView().environment(model))
                statsHost.appearance = NSAppearance(named: appearanceName)
                statsHost.frame = NSRect(origin: .zero, size: size)
                statsHost.layoutSubtreeIfNeeded()
                XCTAssertGreaterThan(statsHost.fittingSize.height, 0)
            }
        }
    }

    func testContinuousVisitAcrossMidnightCountsAVisitOnTheNewDay() async throws {
        let clock = TestClock(try gmtDate(2026, 12, 9, 23, 59))
        let store = try SessionStore(defaults: makeDefaults())
        let browsers = StubBrowsers()
        let usage = StubUsage()
        let model = makeModel(store: store, browsers: browsers, usage: usage, clock: clock)
        model.addSessionSite("youtube.com")

        // Stay on youtube.com up to exact midnight: Dec 9 gets 1m and 1 visit; Dec 10 has nothing yet.
        await browse("https://youtube.com/", minutes: 1, model: model, browsers: browsers, clock: clock)
        XCTAssertEqual(clock.date, try gmtDate(2026, 12, 10, 0, 0))
        await model.monitorBrowsers(at: clock.date)
        XCTAssertTrue(model.statisticsSummary(for: .today, at: clock.date).websites.isEmpty)

        // Continue past midnight: Dec 10 receives both the time and 1 visit (never "0 visits").
        clock.date = clock.date.addingTimeInterval(5)
        await model.monitorBrowsers(at: clock.date)
        let dec10 = model.statisticsSummary(for: .today, at: clock.date)
        XCTAssertEqual(dec10.websites.map(\.domain), ["youtube.com"])
        XCTAssertEqual(dec10.websites.map(\.seconds), [5])
        XCTAssertEqual(dec10.websites.map(\.visits), [1])
    }

    func testSleepDuringInFlightFrontTabQueryDoesNotRearmTracker() async throws {
        let clock = TestClock(try gmtDate(2026, 12, 10, 10, 0))
        let store = try SessionStore(defaults: makeDefaults())
        let browsers = StubBrowsers()
        let usage = StubUsage()
        let model = makeModel(store: store, browsers: browsers, usage: usage, clock: clock)
        model.addSessionSite("youtube.com")
        await browsers.setFrontURL("https://youtube.com/")

        // First sample establishes an active stretch on youtube.com, then sleep fires mid-query on the next sample.
        await model.monitorBrowsers(at: clock.date)
        clock.date = clock.date.addingTimeInterval(2)
        await browsers.setOnFrontTabURL {
            model.handleSystemSleep(at: clock.date)
            clock.date = clock.date.addingTimeInterval(3_600)
        }
        await model.monitorBrowsers(at: clock.date)

        // While asleep, further polls are ignored; after wake, the previous pre-sleep stretch does not credit sleep.
        await model.monitorBrowsers(at: clock.date.addingTimeInterval(1))
        await browsers.setOnFrontTabURL {}
        model.handleSystemWake(at: clock.date)
        await browsers.setFrontURL(nil)
        await model.monitorBrowsers(at: clock.date.addingTimeInterval(1))

        let today = model.statisticsSummary(for: .today, at: clock.date.addingTimeInterval(1))
        XCTAssertEqual(today.totalSeconds, 0, accuracy: 0.1)
        XCTAssertEqual(today.websites.map(\.visits), [1])
    }

    private func makeModel(
        store: SessionStore,
        browsers: StubBrowsers,
        usage: StubUsage,
        clock: TestClock
    ) -> FocuswardModel {
        FocuswardModel(
            store: store,
            browserAutomation: browsers,
            usage: usage.probe,
            monitorsBrowsersAutomatically: false,
            now: { clock.date },
            calendar: gmtCalendar
        )
    }

    /// Samples the front tab every 5 seconds, the most one sample credits, for the given minutes.
    private func browse(
        _ url: String?,
        minutes: Int,
        model: FocuswardModel,
        browsers: StubBrowsers,
        clock: TestClock
    ) async {
        await browsers.setFrontURL(url)
        for _ in 0..<(minutes * 12) {
            await model.monitorBrowsers(at: clock.date)
            clock.date = clock.date.addingTimeInterval(5)
        }
    }
}

@MainActor
private final class StubUsage {
    var browser: SupportedBrowser? = .chrome
    var isActive = true

    var probe: UsageProbe {
        UsageProbe(frontmostBrowser: { self.browser }, isUserActive: { self.isActive })
    }
}

private actor StubBrowsers: BrowserTabAutomation {
    private var tabs: [BrowserTabSnapshot] = []
    private var frontURL: String?
    private var onFrontTabURL: (@MainActor @Sendable () -> Void)?

    func setTabs(_ urls: [String]) {
        tabs = urls.enumerated().map { index, url in
            BrowserTabSnapshot(browser: .chrome, target: .windowTab(windowIndex: 1, tabIndex: index + 1), url: url)
        }
    }

    func setFrontURL(_ url: String?) {
        frontURL = url
    }

    func setOnFrontTabURL(_ action: @escaping @MainActor @Sendable () -> Void) {
        onFrontTabURL = action
    }

    func scan() -> BrowserScanResult {
        BrowserScanResult(tabs: tabs, errors: [])
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool {
        true
    }

    func frontTabURL(of browser: SupportedBrowser) async -> String? {
        await onFrontTabURL?()
        return browser == .chrome ? frontURL : nil
    }
}
