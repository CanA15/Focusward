import XCTest

@testable import Focusward

final class FocusStatisticsTests: XCTestCase {
    private var calendar: Calendar { gmtCalendar }

    func testRecordsWebsiteTimeAcrossHourAndDayBoundariesAndCapsOneRecording() throws {
        var stats = FocusStatistics()
        stats.recordWebsiteTime(
            domain: "youtube.com", from: try date(2026, 8, 27, 23, 50), to: try date(2026, 8, 28, 0, 10),
            calendar: calendar)

        let day1 = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        let day2 = try XCTUnwrap(stats.dailyRecords["2026-08-28"])
        XCTAssertEqual(day1.websiteSecondsByHour, ["youtube.com": [23: 600]])
        XCTAssertEqual(day2.websiteSecondsByHour, ["youtube.com": [0: 600]])

        // A recording never credits more than an hour, however far apart its dates are.
        let start = try date(2026, 8, 28, 10, 30)
        stats.recordWebsiteTime(
            domain: "reddit.com", from: start, to: start.addingTimeInterval(5 * 3_600), calendar: calendar)
        XCTAssertEqual(stats.dailyRecords["2026-08-28"]?.websiteSecondsByDomain["reddit.com"] ?? 0, 3_600)
        XCTAssertEqual(stats.dailyRecords["2026-08-28"]?.websiteSecondsByHour["reddit.com"], [10: 1_800, 11: 1_800])
    }

    func testNormalizesDomainsAndRejectsInvalidValues() throws {
        var stats = FocusStatistics()
        let now = try date(2026, 8, 27, 14, 0)

        stats.recordWebsiteTime(
            domain: "https://www.YouTube.com/watch?v=secret", from: now, to: now.addingTimeInterval(30),
            calendar: calendar)
        stats.recordWebsiteTime(domain: "youtube.com", from: now, to: now, calendar: calendar)
        stats.recordWebsiteTime(domain: "youtube.com", from: now, to: now.addingTimeInterval(-30), calendar: calendar)
        stats.recordWebsiteTime(domain: "not a domain", from: now, to: now.addingTimeInterval(30), calendar: calendar)
        stats.recordWebsiteVisit(domain: "www.youtube.com", at: now, calendar: calendar)
        stats.recordWebsiteVisit(domain: "invalid", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "https://www.YouTube.com/watch?v=secret", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "youtube.com", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "not a domain", at: now, calendar: calendar)

        let record = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        XCTAssertEqual(record.websiteSecondsByHour, ["youtube.com": [14: 30]])
        XCTAssertEqual(record.websiteVisits, ["youtube.com": 1])
        XCTAssertEqual(record.blockedAttemptsByDomain, ["youtube.com": 2])
    }

    func testSummarisesTimeframesSortsWebsitesAndPeaksOnlyOnFinishedDays() throws {
        var stats = FocusStatistics()
        let now = try date(2026, 8, 27, 15, 0)
        // Recordings happen as time passes, so they're made in order.
        try record(&stats, "x.com", minutes: 20, at: date(2026, 8, 10, 9, 0))
        try record(&stats, "youtube.com", minutes: 30, at: date(2026, 8, 26, 9, 0))
        stats.recordWebsiteVisit(domain: "youtube.com", at: try date(2026, 8, 26, 9, 0), calendar: calendar)
        stats.recordBlockedAttempt(domain: "x.com", at: try date(2026, 8, 26, 9, 0), calendar: calendar)
        try record(&stats, "reddit.com", minutes: 45, at: date(2026, 8, 26, 20, 0))
        stats.recordWebsiteVisit(domain: "reddit.com", at: try date(2026, 8, 26, 20, 0), calendar: calendar)
        try record(&stats, "youtube.com", minutes: 90, at: date(2026, 8, 27, 9, 0))
        stats.recordWebsiteVisit(domain: "youtube.com", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "x.com", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "tiktok.com", at: now, calendar: calendar)

        let week = stats.summary(for: .sevenDays, asOf: now, calendar: calendar)
        XCTAssertEqual(week.totalSeconds, 165 * 60, accuracy: 0.1)
        XCTAssertEqual(week.websites.map(\.domain), ["youtube.com", "reddit.com"])
        XCTAssertEqual(week.websites.map(\.visits), [2, 1])
        XCTAssertEqual(week.websites.first?.share ?? 0, 120.0 / 165.0, accuracy: 0.0001)
        XCTAssertEqual(week.totalBlockedAttempts, 3)
        XCTAssertEqual(week.distinctBlockedWebsites, 2)
        XCTAssertEqual(week.bars.count, 7)
        XCTAssertEqual(week.bars.reduce(0) { $0 + $1.totalSeconds }, week.totalSeconds, accuracy: 0.1)
        XCTAssertEqual(week.bars.map(\.isPartial), [false, false, false, false, false, false, true])
        // Today has the most time so far, but it isn't over, so the peak is yesterday.
        XCTAssertEqual(week.peakBar?.tooltipLabel, "Wed, Aug 26")
        XCTAssertEqual(week.bars.last?.seconds(for: "youtube.com") ?? 0, 90 * 60, accuracy: 0.1)
        XCTAssertEqual(week.bars.last?.seconds(for: "reddit.com") ?? -1, 0)

        let today = stats.summary(for: .today, asOf: now, calendar: calendar)
        XCTAssertEqual(today.totalSeconds, 90 * 60, accuracy: 0.1)
        XCTAssertEqual(today.bars.count, 24)
        XCTAssertNil(today.trendPercent)
        XCTAssertEqual(today.websites.map(\.domain), ["youtube.com"])

        let month = stats.summary(for: .thirtyDays, asOf: now, calendar: calendar)
        XCTAssertEqual(month.bars.count, 30)
        XCTAssertEqual(month.totalSeconds, 185 * 60, accuracy: 0.1)
        XCTAssertEqual(month.websites.map(\.domain), ["youtube.com", "reddit.com", "x.com"])
        XCTAssertEqual(month.websites.last?.visits, 0)
    }

    func testTodayHasHourlyBarsWithPartialAndFutureHoursInBothClockFormats() throws {
        var stats = FocusStatistics()
        let now = try date(2026, 12, 8, 13, 20)
        try record(&stats, "youtube.com", minutes: 20, at: date(2026, 12, 8, 0, 50))
        try record(&stats, "reddit.com", minutes: 15, at: date(2026, 12, 8, 9, 0))
        try record(&stats, "youtube.com", minutes: 18, at: date(2026, 12, 8, 13, 0))

        let today = stats.summary(for: .today, asOf: now, calendar: calendar)
        XCTAssertEqual(today.dateRangeLabel, "Tue, Dec 8")
        XCTAssertEqual(today.bars.filter(\.showsAxisLabel).map(\.axisLabel), ["12 AM", "6 AM", "12 PM", "6 PM"])
        XCTAssertEqual(today.bars[0].seconds(for: "youtube.com"), 600, accuracy: 0.1)
        XCTAssertEqual(today.bars[1].tooltipLabel, "1 AM – 2 AM")
        XCTAssertEqual(today.bars[23].tooltipLabel, "11 PM – 12 AM")
        XCTAssertEqual(today.bars.filter(\.isPartial).map(\.id), ["hour-13"])
        XCTAssertEqual(today.bars.filter(\.isFuture).count, 10)
        // The current hour has the most time, but the peak is the busiest finished hour.
        XCTAssertEqual(today.peakBar?.tooltipLabel, "9 AM – 10 AM")

        let today24 = stats.summary(for: .today, asOf: now, clockFormat: .twentyFourHour, calendar: calendar)
        XCTAssertEqual(today24.bars.filter(\.showsAxisLabel).map(\.axisLabel), ["00:00", "06:00", "12:00", "18:00"])
        XCTAssertEqual(today24.bars[13].tooltipLabel, "13:00 – 14:00")
        XCTAssertEqual(today24.bars[23].tooltipLabel, "23:00 – 24:00")
        XCTAssertEqual(today24.totalSeconds, today.totalSeconds, accuracy: 0.1)
    }

    func testSevenDayAndThirtyDayAxisTooltipAndDateRangeLabels() throws {
        var stats = FocusStatistics()
        let now = try date(2026, 12, 8, 18, 15)
        try record(&stats, "youtube.com", minutes: 25, at: date(2026, 12, 7, 17, 0))

        let week = stats.summary(for: .sevenDays, asOf: now, calendar: calendar)
        XCTAssertEqual(week.dateRangeLabel, "Dec 2 – Dec 8")
        XCTAssertEqual(week.bars.map(\.axisLabel), ["Wed", "Thu", "Fri", "Sat", "Sun", "Mon", "Today"])
        XCTAssertEqual(
            week.bars.map(\.tooltipLabel),
            ["Wed, Dec 2", "Thu, Dec 3", "Fri, Dec 4", "Sat, Dec 5", "Sun, Dec 6", "Mon, Dec 7", "Today, Dec 8"]
        )
        XCTAssertEqual(week.peakBar?.tooltipLabel, "Mon, Dec 7")

        let month = stats.summary(for: .thirtyDays, asOf: now, calendar: calendar)
        XCTAssertEqual(month.dateRangeLabel, "Nov 9 – Dec 8")
        XCTAssertEqual(
            month.bars.filter(\.showsAxisLabel).map(\.axisLabel),
            ["Nov 9", "Nov 16", "Nov 23", "Nov 30", "Today"]
        )
        XCTAssertEqual(month.peakBar?.tooltipLabel, "Dec 7")
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(month.peakBar?.totalSeconds ?? 0), "25m")
    }

    func testTrendNeedsThirtyMinutesBeforeAndProratesThePriorWindowsLastDay() throws {
        var stats = FocusStatistics()
        // 6 AM: a quarter of today has passed, so the prior window's last day counts a quarter of its time.
        let now = try date(2026, 8, 27, 6, 0)
        try record(&stats, "youtube.com", minutes: 20, at: date(2026, 8, 19, 9, 0))
        XCTAssertNil(stats.summary(for: .sevenDays, asOf: now, calendar: calendar).trendPercent)

        try record(&stats, "youtube.com", minutes: 60, at: date(2026, 8, 20, 9, 0))
        try record(&stats, "youtube.com", minutes: 30, at: date(2026, 8, 24, 9, 0))
        // Prior: 20m + 60m × 0.25 = 35m. Current: 30m. (30 − 35) / 35 = −14%.
        XCTAssertEqual(stats.summary(for: .sevenDays, asOf: now, calendar: calendar).trendPercent, -14)

        try record(&stats, "reddit.com", minutes: 40, at: date(2026, 8, 26, 9, 0))
        XCTAssertEqual(stats.summary(for: .sevenDays, asOf: now, calendar: calendar).trendPercent, 100)

        // The 30-day window compares with the 30 days before it, which hold nothing.
        XCTAssertNil(stats.summary(for: .thirtyDays, asOf: now, calendar: calendar).trendPercent)
    }

    func testDailyAverageCountsOnlyThePartOfTodayThatHasPassed() throws {
        var stats = FocusStatistics()
        let now = try date(2026, 8, 27, 12, 0)
        try record(&stats, "youtube.com", minutes: 60, at: date(2026, 8, 1, 9, 0))
        try record(&stats, "youtube.com", minutes: 60, at: date(2026, 8, 21, 9, 0))
        try record(&stats, "youtube.com", minutes: 45, at: date(2026, 8, 27, 9, 0))

        // 105m over 6.5 days.
        let week = stats.summary(for: .sevenDays, asOf: now, calendar: calendar)
        XCTAssertEqual(week.dailyAverageSeconds, 105 * 60 / 6.5, accuracy: 0.1)
        // Today compares with the average of the last 7 days.
        XCTAssertEqual(
            stats.summary(for: .today, asOf: now, calendar: calendar).dailyAverageSeconds, week.dailyAverageSeconds)
        XCTAssertEqual(
            stats.summary(for: .thirtyDays, asOf: now, calendar: calendar).dailyAverageSeconds,
            165 * 60 / 29.5,
            accuracy: 0.1
        )
    }

    func testDecodesStatisticsFromEarlierVersionsKeepingBlockedVisits() throws {
        let since = try date(2026, 8, 27, 10, 0)
        let legacy = LegacyStatistics(
            dailyRecords: [
                "2026-08-27": LegacyDailyRecord(
                    focusedSeconds: 600,
                    focusedSecondsByHour: [10: 600],
                    completedSessions: 1,
                    blockedAttemptsByDomain: ["x.com": 2],
                    savedSecondsByDomain: ["x.com": 54_000],
                    frictionSaves: 1
                )
            ],
            openBlockedSpans: [
                "x.com": LegacyBlockedSpan(since: since, until: since.addingTimeInterval(600), source: "session")
            ]
        )

        let decoded = try PropertyListDecoder().decode(
            FocusStatistics.self,
            from: try PropertyListEncoder().encode(legacy)
        )

        let record = try XCTUnwrap(decoded.dailyRecords["2026-08-27"])
        XCTAssertEqual(record.blockedAttemptsByDomain, ["x.com": 2])
        XCTAssertTrue(record.websiteSecondsByHour.isEmpty)
        XCTAssertTrue(record.websiteVisits.isEmpty)

        // Block Session time and hold-to-unlock counts are dropped on the next save.
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .xml
        let saved = try encoder.encode(decoded)
        let plist = try XCTUnwrap(String(data: saved, encoding: .utf8))
        XCTAssertFalse(plist.contains("focusedSeconds"))
        XCTAssertFalse(plist.contains("frictionSaves"))
        XCTAssertEqual(try PropertyListDecoder().decode(FocusStatistics.self, from: saved), decoded)
    }

    func testFormatsWebsiteDurationsAndShares() {
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(0), "0m")
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(.nan), "0m")
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(20), "<1m")
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(45 * 60 + 29), "45m")
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(2 * 3_600), "2h")
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(2 * 3_600 + 6 * 60), "2h 6m")
        XCTAssertEqual(FocusStatistics.formatWebsiteDuration(.infinity), "0m")

        XCTAssertEqual(FocusStatistics.formatPercentShare(0), "0%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(.nan), "0%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(0.004), "<1%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(299.0 / 300.0), "99%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(0.286), "29%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(1), "100%")
    }

    func testPrunesRecordsOlderThanNinetyDays() throws {
        var stats = FocusStatistics()
        stats.recordBlockedAttempt(domain: "x.com", at: try date(2026, 1, 1, 10, 0), calendar: calendar)
        try record(&stats, "youtube.com", minutes: 5, at: date(2026, 8, 27, 10, 0))

        XCTAssertNil(stats.dailyRecords["2026-01-01"])
        XCTAssertNotNil(stats.dailyRecords["2026-08-27"])
    }

    func testClampsOutOfBoundsDecodedStatisticsValues() throws {
        let corrupt = CorruptStatistics(dailyRecords: [
            "2026-08-27": CorruptDailyRecord(
                websiteSecondsByHour: [
                    "https://www.youtube.com/watch?v=1": [10: 99_999, 99: 100, 11: -5, 12: .infinity],
                    "invalid": [10: 100],
                ],
                websiteVisits: ["youtube.com": -3, "reddit.com": 2_000_000],
                blockedAttemptsByDomain: ["https://www.youtube.com/watch?v=1": 2_000_000, "invalid": 10]
            ),
            "not-a-date": CorruptDailyRecord(
                websiteSecondsByHour: [:], websiteVisits: [:], blockedAttemptsByDomain: ["x.com": 1]),
        ])
        let data = try PropertyListEncoder().encode(corrupt)

        let decoded = try PropertyListDecoder().decode(FocusStatistics.self, from: data)
        XCTAssertNil(decoded.dailyRecords["not-a-date"])
        let record = try XCTUnwrap(decoded.dailyRecords["2026-08-27"])
        XCTAssertEqual(record.websiteSecondsByHour, ["youtube.com": [10: DailyStatisticsRecord.maxHourlySeconds]])
        XCTAssertEqual(record.websiteVisits, ["reddit.com": DailyStatisticsRecord.maxCount])
        XCTAssertEqual(record.blockedAttemptsByDomain, ["youtube.com": DailyStatisticsRecord.maxCount])
    }

    func testKeepsAtMostTwoHundredWebsitesADay() throws {
        var stats = FocusStatistics()
        let start = try date(2026, 8, 27, 10, 0)
        for index in 0...DailyStatisticsRecord.maxDomainsPerDay {
            stats.recordWebsiteTime(
                domain: "site\(index).com", from: start, to: start.addingTimeInterval(10), calendar: calendar)
        }
        let record = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        XCTAssertEqual(record.websiteSecondsByHour.count, DailyStatisticsRecord.maxDomainsPerDay)
        XCTAssertNil(record.websiteSecondsByHour["site200.com"])

        // A website already counted keeps counting.
        stats.recordWebsiteTime(domain: "site0.com", from: start, to: start.addingTimeInterval(10), calendar: calendar)
        XCTAssertEqual(stats.dailyRecords["2026-08-27"]?.websiteSecondsByDomain["site0.com"] ?? 0, 20)
    }

    func testSessionStorePreservesUnreadableStatisticsData() throws {
        let defaults = try makeDefaults()
        let unreadable = Data("corrupt-stats".utf8)
        defaults.set(unreadable, forKey: "focusStatistics")

        let store = SessionStore(defaults: defaults)
        XCTAssertThrowsError(try store.loadStatistics())
        XCTAssertNil(try store.loadStatistics())
        XCTAssertEqual(defaults.data(forKey: "unreadableFocusStatistics"), unreadable)
    }

    func testRejectsImpossibleCalendarDatesAndCapsDecodedRecords() throws {
        var manyRecords: [String: DailyStatisticsRecord] = [:]
        let start = try date(2026, 1, 1, 10, 0)
        let record = DailyStatisticsRecord(blockedAttemptsByDomain: ["x.com": 1])
        for offset in 0..<120 {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: start))
            manyRecords[FocusStatistics.dayKey(for: day, calendar: calendar)] = record
        }
        manyRecords["2026-02-31"] = record
        manyRecords["2099-12-31"] = record

        var stats = FocusStatistics(dailyRecords: manyRecords)
        XCTAssertNil(stats.dailyRecords["2026-02-31"])
        XCTAssertEqual(stats.dailyRecords.count, FocusStatistics.maxRetainedDays)

        stats.recordBlockedAttempt(domain: "x.com", at: try date(2026, 4, 30, 12, 0), calendar: calendar)
        XCTAssertNil(stats.dailyRecords["2099-12-31"])
        XCTAssertLessThanOrEqual(stats.dailyRecords.count, FocusStatistics.maxRetainedDays)
    }

    // One recording credits at most an hour, so longer stretches are recorded an hour at a time.
    private func record(_ stats: inout FocusStatistics, _ domain: String, minutes: Int, at start: Date) {
        for offset in stride(from: 0, to: minutes, by: 60) {
            let from = start.addingTimeInterval(TimeInterval(offset * 60))
            let length = TimeInterval(min(60, minutes - offset) * 60)
            stats.recordWebsiteTime(domain: domain, from: from, to: from.addingTimeInterval(length), calendar: calendar)
        }
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try gmtDate(year, month, day, hour, minute)
    }
}

final class WebsiteTimeTrackerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 2_000_000_000)

    func testCreditsTheWebsiteSeenAtThePreviousSampleUpToFiveSeconds() {
        var tracker = WebsiteTimeTracker()
        XCTAssertEqual(tracker.observe("youtube.com", at: start), .init(credit: nil, visitStart: "youtube.com"))
        XCTAssertEqual(
            tracker.observe("youtube.com", at: start.addingTimeInterval(1)).credit,
            WebsiteTimeTracker.Credit(domain: "youtube.com", start: start, end: start.addingTimeInterval(1))
        )

        // A slow or missed sample never credits more than five seconds.
        let late = tracker.observe(nil, at: start.addingTimeInterval(31))
        XCTAssertEqual(late.credit?.end, start.addingTimeInterval(6))
        XCTAssertNil(tracker.observe(nil, at: start.addingTimeInterval(32)).credit)

        // A clock that goes backwards credits nothing and does not start a phantom visit.
        _ = tracker.observe("reddit.com", at: start.addingTimeInterval(40))
        let backwards = tracker.observe("reddit.com", at: start.addingTimeInterval(39))
        XCTAssertNil(backwards.credit)
        XCTAssertNil(backwards.visitStart)

        // A stall longer than the visit gap on the same website starts a new visit, still capped at 5s credit.
        let stalled = tracker.observe("reddit.com", at: start.addingTimeInterval(160))
        XCTAssertEqual(
            stalled.credit,
            WebsiteTimeTracker.Credit(
                domain: "reddit.com",
                start: start.addingTimeInterval(39),
                end: start.addingTimeInterval(44)
            )
        )
        XCTAssertEqual(stalled.visitStart, "reddit.com")
    }

    func testReturningWithinAMinuteContinuesTheVisit() {
        var tracker = WebsiteTimeTracker()
        XCTAssertEqual(tracker.observe("youtube.com", at: start).visitStart, "youtube.com")
        XCTAssertNil(tracker.observe("youtube.com", at: start.addingTimeInterval(1)).visitStart)
        XCTAssertEqual(tracker.observe("reddit.com", at: start.addingTimeInterval(2)).visitStart, "reddit.com")

        // youtube.com left the screen at 2s, so back at 61s continues the visit. Back 61s after leaving is a new one.
        XCTAssertNil(tracker.observe("youtube.com", at: start.addingTimeInterval(61)).visitStart)
        _ = tracker.observe(nil, at: start.addingTimeInterval(62))
        XCTAssertEqual(tracker.observe("youtube.com", at: start.addingTimeInterval(123)).visitStart, "youtube.com")

        // After a reset, such as sleep, the next sample starts fresh and credits nothing.
        tracker.reset()
        let afterReset = tracker.observe("youtube.com", at: start.addingTimeInterval(124))
        XCTAssertNil(afterReset.credit)
        XCTAssertEqual(afterReset.visitStart, "youtube.com")
    }

    func testPrunesFutureEntriesAfterBackwardClockJump() {
        var tracker = WebsiteTimeTracker()
        XCTAssertEqual(tracker.observe("youtube.com", at: start.addingTimeInterval(100)).visitStart, "youtube.com")

        // Jump the clock backward; the future-dated youtube.com entry must be pruned instead of retained.
        _ = tracker.observe(nil, at: start.addingTimeInterval(10))
        XCTAssertEqual(tracker.observe("youtube.com", at: start.addingTimeInterval(20)).visitStart, "youtube.com")
    }
}

final class StatisticsCopyTests: XCTestCase {
    func testDescribesTimeTrendsHeadersAndBars() throws {
        var stats = FocusStatistics()
        let calendar = gmtCalendar
        let now = try gmtDate(2026, 12, 8, 16, 30)
        for (domain, day, minutes) in [("youtube.com", 1, 50), ("youtube.com", 7, 30), ("reddit.com", 8, 10)] {
            let start = try gmtDate(2026, 12, day, 9, 0)
            stats.recordWebsiteTime(
                domain: domain, from: start, to: start.addingTimeInterval(TimeInterval(minutes * 60)),
                calendar: calendar)
        }

        let week = stats.summary(for: .sevenDays, asOf: now, calendar: calendar)
        // Prior week: 50m × 16.5/24 = 34m 22s. This week: 40m → +16%.
        XCTAssertEqual(StatisticsCopy.timeDetail(for: week), "+16% vs last week")
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: week, hoveredBar: nil, preview: nil), "Peak Mon, Dec 7 · 30m")

        let reddit = try XCTUnwrap(week.websites.first { $0.domain == "reddit.com" })
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: week, hoveredBar: nil, preview: reddit), "10m · 25% of your time")
        let today = try XCTUnwrap(week.bars.last)
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: week, hoveredBar: today, preview: reddit),
            "Today, Dec 8 · 10m of 10m so far"
        )
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: week, hoveredBar: week.bars[0], preview: reddit),
            "Wed, Dec 2 · 0m"
        )
        XCTAssertEqual(StatisticsCopy.barValue(today, preview: nil), "10m so far")
        XCTAssertEqual(
            StatisticsCopy.barDescription(week.bars[5], preview: nil, isPeak: true), "Mon, Dec 7, 30m, peak")
        XCTAssertEqual(
            StatisticsCopy.barDescription(week.bars[5], preview: reddit, isPeak: false),
            "Mon, Dec 7, reddit.com 0m of 30m"
        )
        XCTAssertEqual(
            StatisticsCopy.barDescription(week.bars[0], preview: reddit, isPeak: false),
            "Wed, Dec 2, 0m"
        )

        let day = stats.summary(for: .today, asOf: now, calendar: calendar)
        XCTAssertEqual(StatisticsCopy.timeDetail(for: day), "So far · most on reddit.com")
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: day, hoveredBar: day.bars[20], preview: nil), "8 PM – 9 PM · not yet")
        XCTAssertEqual(StatisticsCopy.barDescription(day.bars[20], preview: nil, isPeak: false), "8 PM – 9 PM, not yet")

        // Dec 8–14 holds 10m; the week before holds 50m (Dec 7 counts for none of its time at midnight).
        let quieter = stats.summary(for: .sevenDays, asOf: try gmtDate(2026, 12, 14, 0, 0), calendar: calendar)
        XCTAssertEqual(StatisticsCopy.timeDetail(for: quieter), "−80% vs last week")
        XCTAssertEqual(
            StatisticsCopy.timeDetail(for: FocusStatistics().summary(for: .today, asOf: now)), "Nothing yet today")
        XCTAssertEqual(StatisticsCopy.blockedWebsitesDetail(count: 3), "Across 3 websites")
        XCTAssertEqual(
            StatisticsCopy.emptyTableMessage(for: .sevenDays, hasListedWebsites: false),
            "Add websites to Block Session or Daily Limits to see your time on them."
        )
    }

    func testShowsRecordedDurationForFutureHourAfterBackwardClockShift() throws {
        var stats = FocusStatistics()
        let laterHour = try gmtDate(2026, 12, 8, 20, 0)
        stats.recordWebsiteTime(
            domain: "youtube.com", from: laterHour, to: laterHour.addingTimeInterval(10 * 60), calendar: gmtCalendar)

        // Clock jumped backward to 4 PM: hour 20 is future with recorded time, hour 21 is future with 0 time.
        let day = stats.summary(for: .today, asOf: try gmtDate(2026, 12, 8, 16, 30), calendar: gmtCalendar)
        XCTAssertTrue(day.bars[20].isFuture)
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: day, hoveredBar: day.bars[20], preview: nil), "8 PM – 9 PM · 10m")
        XCTAssertEqual(
            StatisticsCopy.barDescription(day.bars[20], preview: nil, isPeak: false), "8 PM – 9 PM, 10m")
        XCTAssertEqual(
            StatisticsCopy.chartHeader(summary: day, hoveredBar: day.bars[21], preview: nil), "9 PM – 10 PM · not yet")
        XCTAssertEqual(
            StatisticsCopy.barDescription(day.bars[21], preview: nil, isPeak: false), "9 PM – 10 PM, not yet")
    }
}

private struct CorruptStatistics: Encodable {
    let dailyRecords: [String: CorruptDailyRecord]
}

private struct CorruptDailyRecord: Encodable {
    let websiteSecondsByHour: [String: [Int: TimeInterval]]
    let websiteVisits: [String: Int]
    let blockedAttemptsByDomain: [String: Int]
}

private struct LegacyStatistics: Encodable {
    let dailyRecords: [String: LegacyDailyRecord]
    let openBlockedSpans: [String: LegacyBlockedSpan]
}

private struct LegacyDailyRecord: Encodable {
    let focusedSeconds: TimeInterval
    let focusedSecondsByHour: [Int: TimeInterval]
    let completedSessions: Int
    let blockedAttemptsByDomain: [String: Int]
    let savedSecondsByDomain: [String: TimeInterval]
    let frictionSaves: Int
}

private struct LegacyBlockedSpan: Encodable {
    let since: Date
    let until: Date
    let source: String
}
