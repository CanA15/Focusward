import XCTest

@testable import Focusward

final class FocusStatisticsTests: XCTestCase {
    private var calendar: Calendar { gmtCalendar }

    func testRecordsFocusSessionsAcrossHourAndDayBoundaries() throws {
        var stats = FocusStatistics()
        let start = try date(2026, 8, 27, 23, 30)
        let end = try date(2026, 8, 28, 1, 15)

        stats.recordFocusSession(from: start, to: end, completed: true, calendar: calendar)

        let day1 = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        let day2 = try XCTUnwrap(stats.dailyRecords["2026-08-28"])
        XCTAssertEqual(day1.focusedSeconds, 30 * 60, accuracy: 0.1)
        XCTAssertEqual(day1.focusedSecondsByHour[23] ?? 0, 30 * 60, accuracy: 0.1)
        XCTAssertEqual(day1.completedSessions, 0)

        XCTAssertEqual(day2.focusedSeconds, 75 * 60, accuracy: 0.1)
        XCTAssertEqual(day2.focusedSecondsByHour[0] ?? 0, 60 * 60, accuracy: 0.1)
        XCTAssertEqual(day2.focusedSecondsByHour[1] ?? 0, 15 * 60, accuracy: 0.1)
        XCTAssertEqual(day2.completedSessions, 1)
    }

    func testNormalizesBlockedDomainsAndRejectsInvalidValues() throws {
        var stats = FocusStatistics()
        let now = try date(2026, 8, 27, 14, 0)

        stats.recordBlockedAttempt(domain: "https://www.YouTube.com/watch?v=secret", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "youtube.com", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "not a domain", at: now, calendar: calendar)

        let record = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        XCTAssertEqual(record.blockedAttemptsByDomain, ["youtube.com": 2])
    }

    func testComputesTimeframeSummariesPeakBarAndTrend() throws {
        var stats = FocusStatistics()
        let today = try date(2026, 8, 27, 15, 0)
        let yesterday = try date(2026, 8, 26, 10, 0)
        let priorWeekDay = try date(2026, 8, 18, 10, 0)

        stats.recordFocusSession(
            from: priorWeekDay, to: priorWeekDay.addingTimeInterval(2 * 3_600), completed: true, calendar: calendar)
        stats.recordFocusSession(
            from: yesterday, to: yesterday.addingTimeInterval(3 * 3_600), completed: true, calendar: calendar)
        stats.recordFocusSession(from: today.addingTimeInterval(-3_600), to: today, completed: true, calendar: calendar)
        stats.recordBlockedAttempt(domain: "x.com", at: today, calendar: calendar)
        stats.recordBlockedAttempt(domain: "x.com", at: yesterday, calendar: calendar)
        stats.recordBlockedAttempt(domain: "youtube.com", at: today, calendar: calendar)
        stats.recordFrictionSave(at: today, calendar: calendar)
        stats.recordFrictionSave(at: yesterday, calendar: calendar)

        let weekSummary = stats.summary(for: .sevenDays, asOf: today, calendar: calendar)
        XCTAssertEqual(weekSummary.totalFocusSeconds, 4 * 3_600, accuracy: 0.1)
        XCTAssertEqual(weekSummary.completedSessions, 2)
        XCTAssertEqual(weekSummary.focusTrendPercent, 100)
        XCTAssertEqual(weekSummary.totalBlockedAttempts, 3)
        XCTAssertEqual(weekSummary.distinctBlockedWebsites, 2)
        XCTAssertEqual(weekSummary.frictionSaves, 2)
        XCTAssertEqual(weekSummary.bars.count, 7)
        XCTAssertEqual(weekSummary.bars.first(where: \.isPeak)?.id, "2026-08-26")
        XCTAssertEqual(weekSummary.topBlockedWebsites.map(\.domain), ["x.com", "youtube.com"])
        XCTAssertEqual(weekSummary.topBlockedWebsites.first?.attempts, 2)

        let todaySummary = stats.summary(for: .today, asOf: today, calendar: calendar)
        XCTAssertEqual(todaySummary.totalFocusSeconds, 3_600, accuracy: 0.1)
        XCTAssertEqual(todaySummary.bars.count, 6)
        XCTAssertNil(todaySummary.focusTrendPercent)

        let monthSummary = stats.summary(for: .thirtyDays, asOf: today, calendar: calendar)
        XCTAssertEqual(monthSummary.bars.count, 30)
        XCTAssertEqual(monthSummary.totalFocusSeconds, 6 * 3_600, accuracy: 0.1)
    }

    func testIncludesInProgressActiveSessionInSummary() throws {
        let stats = FocusStatistics()
        let start = try date(2026, 8, 27, 10, 0)
        let now = start.addingTimeInterval(25 * 60)

        let summary = stats.summary(for: .today, asOf: now, activeSessionStart: start, calendar: calendar)
        XCTAssertEqual(summary.totalFocusSeconds, 25 * 60, accuracy: 0.1)
    }

    func testDecodesStatisticsSavedWithTheRetiredSavedTimeFields() throws {
        let since = try date(2026, 8, 27, 10, 0)
        let legacy = LegacySavedTimeStatistics(
            dailyRecords: [
                "2026-08-27": LegacySavedTimeDailyRecord(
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
        XCTAssertEqual(record.focusedSeconds, 600, accuracy: 0.1)
        XCTAssertEqual(record.completedSessions, 1)
        XCTAssertEqual(record.blockedAttemptsByDomain, ["x.com": 2])
        XCTAssertEqual(record.frictionSaves, 1)
    }

    func testFormatsShareOfBlockedVisits() {
        XCTAssertEqual(FocusStatistics.formatPercentShare(0), "0%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(.nan), "0%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(0.004), "<1%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(299.0 / 300.0), "99%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(0.286), "29%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(1), "100%")
        XCTAssertEqual(FocusStatistics.formatPercentShare(3), "100%")
    }

    func testPrunesRecordsOlderThanNinetyDays() throws {
        var stats = FocusStatistics()
        let oldDate = try date(2026, 1, 1, 10, 0)
        let recentDate = try date(2026, 8, 27, 10, 0)

        stats.recordFrictionSave(at: oldDate, calendar: calendar)
        stats.recordFrictionSave(at: recentDate, calendar: calendar)

        XCTAssertNil(stats.dailyRecords["2026-01-01"])
        XCTAssertEqual(stats.dailyRecords["2026-08-27"]?.frictionSaves, 1)
    }

    func testClampsOutOfBoundsDecodedStatisticsValues() throws {
        let corrupt = CorruptStatistics(dailyRecords: [
            "2026-08-27": CorruptDailyRecord(
                focusedSeconds: .infinity,
                focusedSecondsByHour: [10: 99_999, 99: 100],
                completedSessions: -5,
                blockedAttemptsByDomain: [
                    "https://www.youtube.com/watch?v=1": 2_000_000,
                    "invalid": 10,
                ],
                frictionSaves: -3
            ),
            "not-a-date": CorruptDailyRecord(
                focusedSeconds: 100,
                focusedSecondsByHour: [:],
                completedSessions: 1,
                blockedAttemptsByDomain: [:],
                frictionSaves: 1
            ),
        ])
        let data = try PropertyListEncoder().encode(corrupt)

        let decoded = try PropertyListDecoder().decode(FocusStatistics.self, from: data)
        XCTAssertNil(decoded.dailyRecords["not-a-date"])
        let record = try XCTUnwrap(decoded.dailyRecords["2026-08-27"])
        XCTAssertEqual(record.focusedSeconds, 0)
        XCTAssertEqual(record.focusedSecondsByHour, [10: DailyStatisticsRecord.maxHourlyFocusSeconds])
        XCTAssertEqual(record.completedSessions, 0)
        XCTAssertEqual(record.blockedAttemptsByDomain, ["youtube.com": DailyStatisticsRecord.maxCount])
        XCTAssertEqual(record.frictionSaves, 0)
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

    func testRejectsImpossibleCalendarDatesCapsDecodedRecordsAndHandlesNonFiniteFormatting() throws {
        var manyRecords: [String: DailyStatisticsRecord] = [:]
        let start = try date(2026, 1, 1, 10, 0)
        for offset in 0..<120 {
            let day = try XCTUnwrap(calendar.date(byAdding: .day, value: offset, to: start))
            manyRecords[FocusStatistics.dayKey(for: day, calendar: calendar)] = DailyStatisticsRecord(frictionSaves: 1)
        }
        manyRecords["2026-02-31"] = DailyStatisticsRecord(frictionSaves: 5)
        manyRecords["2099-12-31"] = DailyStatisticsRecord(frictionSaves: 5)

        var stats = FocusStatistics(dailyRecords: manyRecords)
        XCTAssertNil(stats.dailyRecords["2026-02-31"])
        XCTAssertEqual(stats.dailyRecords.count, FocusStatistics.maxRetainedDays)

        let today = try date(2026, 4, 30, 12, 0)
        stats.recordFrictionSave(at: today, calendar: calendar)
        XCTAssertNil(stats.dailyRecords["2099-12-31"])
        XCTAssertLessThanOrEqual(stats.dailyRecords.count, FocusStatistics.maxRetainedDays)

        XCTAssertEqual(FocusStatistics.formatFocusDuration(.nan), "0m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(.infinity), "0m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(-.infinity), "0m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(-5), "0m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(0), "0m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(0.3), "<1s")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(1), "1s")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(45), "45s")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(59.4), "59s")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(59.6), "1m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(90), "1m 30s")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(1_499.9999998), "25m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(45 * 60), "45m")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(59 * 60 + 59), "59m 59s")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(3_599.9999998), "1h")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(3_600), "1h")
        XCTAssertEqual(FocusStatistics.formatFocusDuration(90 * 60), "1h 30m")
    }

    func testFormatsTodayBarsInTwelveHourAndTwentyFourHourClockFormats() throws {
        let stats = FocusStatistics()
        let today = try date(2026, 8, 27, 15, 0)

        let twelveHour = stats.summary(for: .today, asOf: today, clockFormat: .twelveHour, calendar: calendar)
        XCTAssertEqual(twelveHour.dateRangeLabel, "Thu, Aug 27")
        XCTAssertEqual(
            twelveHour.bars.map(\.axisLabel),
            ["12 AM–4 AM", "4 AM–8 AM", "8 AM–12 PM", "12 PM–4 PM", "4 PM–8 PM", "8 PM–12 AM"]
        )
        XCTAssertEqual(
            twelveHour.bars.map(\.tooltipLabel),
            ["12 AM – 4 AM", "4 AM – 8 AM", "8 AM – 12 PM", "12 PM – 4 PM", "4 PM – 8 PM", "8 PM – 12 AM"]
        )

        let twentyFourHour = stats.summary(for: .today, asOf: today, clockFormat: .twentyFourHour, calendar: calendar)
        XCTAssertEqual(
            twentyFourHour.bars.map(\.axisLabel),
            ["00:00–04:00", "04:00–08:00", "08:00–12:00", "12:00–16:00", "16:00–20:00", "20:00–24:00"]
        )
        XCTAssertEqual(
            twentyFourHour.bars.map(\.tooltipLabel),
            ["00:00 – 04:00", "04:00 – 08:00", "08:00 – 12:00", "12:00 – 16:00", "16:00 – 20:00", "20:00 – 24:00"]
        )
    }

    func testCompletedSessionEndingAtExactMidnightCountsOnTheDayItRan() throws {
        var stats = FocusStatistics()
        let start = try date(2026, 8, 27, 23, 30)
        let midnight = try date(2026, 8, 28, 0, 0)

        stats.recordFocusSession(from: start, to: midnight, completed: true, calendar: calendar)

        let day1 = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        XCTAssertEqual(day1.focusedSeconds, 30 * 60, accuracy: 0.1)
        XCTAssertEqual(day1.completedSessions, 1)
        XCTAssertNil(stats.dailyRecords["2026-08-28"])
    }

    func testRecordingAnOlderSessionPreservesNewerRecordsWithPruningReference() throws {
        var stats = FocusStatistics()
        let day1Start = try date(2026, 8, 27, 10, 0)
        let day1End = try date(2026, 8, 27, 10, 25)
        let day4 = try date(2026, 8, 30, 9, 0)

        stats.recordFrictionSave(at: day4, calendar: calendar)
        stats.recordFocusSession(
            from: day1Start,
            to: day1End,
            completed: true,
            pruningRelativeTo: day4,
            calendar: calendar
        )
        XCTAssertEqual(stats.dailyRecords["2026-08-30"]?.frictionSaves, 1)
        XCTAssertEqual(stats.dailyRecords["2026-08-27"]?.focusedSeconds ?? 0, 25 * 60, accuracy: 0.1)
    }
}

extension FocusStatisticsTests {
    func testSummaryIncludesExpiredActiveSessionWithoutDroppingOrOvercounting() throws {
        let stats = FocusStatistics()
        let start = try date(2026, 8, 27, 10, 0)
        let end = try date(2026, 8, 27, 10, 25)

        let inProgress = stats.summary(
            for: .today,
            asOf: start.addingTimeInterval(15 * 60),
            activeSessionStart: start,
            activeSessionEnd: end,
            calendar: calendar
        )
        XCTAssertEqual(inProgress.totalFocusSeconds, 15 * 60, accuracy: 0.1)
        XCTAssertEqual(inProgress.completedSessions, 0)

        let expiredBeforeSettle = stats.summary(
            for: .today,
            asOf: start.addingTimeInterval(35 * 60),
            activeSessionStart: start,
            activeSessionEnd: end,
            calendar: calendar
        )
        XCTAssertEqual(expiredBeforeSettle.totalFocusSeconds, 25 * 60, accuracy: 0.1)
        XCTAssertEqual(expiredBeforeSettle.completedSessions, 1)
    }

    func testTrendCalculationCoversInsufficientPriorZeroNegativeAndThirtyDayWindows() throws {
        var stats = FocusStatistics()
        let today = try date(2026, 8, 27, 15, 0)
        let priorWeek = try date(2026, 8, 18, 10, 0)
        let priorMonth = try date(2026, 7, 15, 10, 0)

        // Prior focus below the 30-minute baseline yields nil trend.
        stats.recordFocusSession(
            from: priorWeek, to: priorWeek.addingTimeInterval(20 * 60), completed: false, calendar: calendar)
        stats.recordFocusSession(from: today.addingTimeInterval(-3_600), to: today, completed: true, calendar: calendar)
        XCTAssertNil(stats.summary(for: .sevenDays, asOf: today, calendar: calendar).focusTrendPercent)

        // Matching prior focus (1h vs 1h) yields 0%.
        stats.recordFocusSession(
            from: priorWeek.addingTimeInterval(20 * 60),
            to: priorWeek.addingTimeInterval(3_600),
            completed: true,
            pruningRelativeTo: today,
            calendar: calendar
        )
        XCTAssertEqual(stats.summary(for: .sevenDays, asOf: today, calendar: calendar).focusTrendPercent, 0)

        // Higher prior focus (1h vs 2h) yields -50%.
        stats.recordFocusSession(
            from: priorWeek.addingTimeInterval(3_600),
            to: priorWeek.addingTimeInterval(2 * 3_600),
            completed: true,
            pruningRelativeTo: today,
            calendar: calendar
        )
        XCTAssertEqual(stats.summary(for: .sevenDays, asOf: today, calendar: calendar).focusTrendPercent, -50)

        // 30-day window compares [Jul 29..Aug 27] (3h total) against [Jun 29..Jul 28] (2h total) = +50%.
        stats.recordFocusSession(
            from: priorMonth,
            to: priorMonth.addingTimeInterval(2 * 3_600),
            completed: true,
            pruningRelativeTo: today,
            calendar: calendar
        )
        XCTAssertEqual(stats.summary(for: .thirtyDays, asOf: today, calendar: calendar).focusTrendPercent, 50)
    }

    func testTrendProratesPriorWindowFinalDayByElapsedDayFraction() throws {
        var stats = FocusStatistics()
        // 2h on each of the 7 prior days (Aug 14..Aug 20) and 6 completed current days (Aug 21..Aug 26), plus 1h today by noon.
        for day in 14...26 {
            let start = try date(2026, 8, day, 10, 0)
            stats.recordFocusSession(
                from: start,
                to: start.addingTimeInterval(2 * 3_600),
                completed: true,
                pruningRelativeTo: try date(2026, 8, 27, 23, 0),
                calendar: calendar
            )
        }
        let noon = try date(2026, 8, 27, 12, 0)
        stats.recordFocusSession(
            from: try date(2026, 8, 27, 10, 0),
            to: try date(2026, 8, 27, 11, 0),
            completed: true,
            calendar: calendar
        )
        // Current 7d = 6*2h + 1h = 13h. Prior 7d = 6*2h + 50%*2h = 13h -> 0%.
        XCTAssertEqual(stats.summary(for: .sevenDays, asOf: noon, calendar: calendar).focusTrendPercent, 0)
    }

    func testTopBlockedWebsitesCapsAtEightAndComputesSharesAccurately() throws {
        var stats = FocusStatistics()
        let today = try date(2026, 8, 27, 14, 0)
        let attemptsByDomain: [(String, Int)] = [
            ("alpha.com", 10),
            ("beta.com", 5),
            ("gamma.com", 5),
            ("delta.com", 4),
            ("epsilon.com", 3),
            ("zeta.com", 2),
            ("eta.com", 2),
            ("theta.com", 2),
            ("iota.com", 1),
            ("kappa.com", 1),
        ]

        for (domain, count) in attemptsByDomain {
            for _ in 0..<count {
                stats.recordBlockedAttempt(domain: domain, at: today, calendar: calendar)
            }
        }

        let summary = stats.summary(for: .today, asOf: today, calendar: calendar)
        XCTAssertEqual(summary.totalBlockedAttempts, 35)
        XCTAssertEqual(summary.distinctBlockedWebsites, 10)
        XCTAssertEqual(summary.topBlockedWebsites.count, 8)
        XCTAssertEqual(
            summary.topBlockedWebsites.map(\.domain),
            ["alpha.com", "beta.com", "gamma.com", "delta.com", "epsilon.com", "eta.com", "theta.com", "zeta.com"]
        )
        // Shares are of all 35 visits, so the top row is not a full bar and the hidden rows still count.
        XCTAssertEqual(summary.topBlockedWebsites[0].shareOfTotal, 10.0 / 35.0, accuracy: 0.001)
        XCTAssertEqual(summary.topBlockedWebsites[0].percentLabel, "29%")
        XCTAssertEqual(summary.topBlockedWebsites[1].shareOfTotal, 5.0 / 35.0, accuracy: 0.001)
        XCTAssertEqual(summary.topBlockedWebsites[1].percentLabel, "14%")
    }

    func testEqualVisitCountsGetEqualSharesInsteadOfFullBars() throws {
        var stats = FocusStatistics()
        let today = try date(2026, 8, 27, 14, 0)
        for domain in ["a.com", "b.com", "c.com", "d.com"] {
            stats.recordBlockedAttempt(domain: domain, at: today, calendar: calendar)
        }

        let summary = stats.summary(for: .today, asOf: today, calendar: calendar)
        XCTAssertEqual(summary.topBlockedWebsites.map(\.percentLabel), ["25%", "25%", "25%", "25%"])
        XCTAssertEqual(summary.topBlockedWebsites.map(\.shareOfTotal).reduce(0, +), 1, accuracy: 0.001)
    }

    func testTodayFourHourBucketsSplitSessionsAndHighlightPeakWindow() throws {
        var stats = FocusStatistics()
        let today = try date(2026, 8, 27, 18, 0)

        // 09:30 -> 10:30 (1h in bucket 2: 8 AM - 12 PM)
        stats.recordFocusSession(
            from: try date(2026, 8, 27, 9, 30),
            to: try date(2026, 8, 27, 10, 30),
            completed: true,
            calendar: calendar
        )
        // 14:00 -> 16:30 (2h in bucket 3: 12 PM - 4 PM, 0.5h in bucket 4: 4 PM - 8 PM)
        stats.recordFocusSession(
            from: try date(2026, 8, 27, 14, 0),
            to: try date(2026, 8, 27, 16, 30),
            completed: true,
            calendar: calendar
        )

        let summary = stats.summary(for: .today, asOf: today, clockFormat: .twelveHour, calendar: calendar)
        XCTAssertEqual(summary.totalFocusSeconds, 3.5 * 3_600, accuracy: 0.1)
        XCTAssertEqual(summary.bars.count, 6)
        XCTAssertEqual(summary.bars[0].hours, 0, accuracy: 0.001)
        XCTAssertEqual(summary.bars[1].hours, 0, accuracy: 0.001)
        XCTAssertEqual(summary.bars[2].hours, 1.0, accuracy: 0.001)
        XCTAssertEqual(summary.bars[3].hours, 2.0, accuracy: 0.001)
        XCTAssertEqual(summary.bars[4].hours, 0.5, accuracy: 0.001)
        XCTAssertEqual(summary.bars[5].hours, 0, accuracy: 0.001)
        XCTAssertEqual(summary.bars.filter(\.isPeak).map(\.id), ["bucket-3"])
        XCTAssertEqual(summary.bars[2].valueLabel, "1h")
        XCTAssertEqual(summary.bars[3].tooltipLabel, "12 PM – 4 PM")
        XCTAssertEqual(summary.bars[3].valueLabel, "2h")
        XCTAssertEqual(summary.bars[4].valueLabel, "30m")
    }

    func testBarLabelsMatchTotalAndGuardsActiveSessionAgainstBackwardClock() throws {
        var stats = FocusStatistics()
        let start = try date(2026, 8, 27, 16, 0)
        stats.recordFocusSession(from: start, to: start.addingTimeInterval(45), completed: false, calendar: calendar)
        let subMinute = stats.summary(for: .today, asOf: start.addingTimeInterval(60), calendar: calendar)
        XCTAssertEqual(FocusStatistics.formatFocusDuration(subMinute.totalFocusSeconds), "45s")
        XCTAssertEqual(subMinute.bars[4].valueLabel, "45s")
        XCTAssertFalse(subMinute.hasActiveSession)

        // Clock stepping before activeSessionStart does not report an active session.
        let backward = stats.summary(
            for: .today,
            asOf: start.addingTimeInterval(-60),
            activeSessionStart: start,
            activeSessionEnd: start.addingTimeInterval(25 * 60),
            calendar: calendar
        )
        XCTAssertFalse(backward.hasActiveSession)

        let active = stats.summary(
            for: .today,
            asOf: start.addingTimeInterval(10 * 60),
            activeSessionStart: start,
            activeSessionEnd: start.addingTimeInterval(25 * 60),
            calendar: calendar
        )
        XCTAssertTrue(active.hasActiveSession)

        // A 25m session crossing a 4-hour bucket boundary at :30 seconds preserves exact seconds in each bucket.
        var split = FocusStatistics()
        let splitStart = try date(2026, 8, 27, 15, 40).addingTimeInterval(30)
        split.recordFocusSession(
            from: splitStart,
            to: splitStart.addingTimeInterval(25 * 60),
            completed: true,
            calendar: calendar
        )
        let splitSummary = split.summary(for: .today, asOf: try date(2026, 8, 27, 18, 0), calendar: calendar)
        XCTAssertEqual(FocusStatistics.formatFocusDuration(splitSummary.totalFocusSeconds), "25m")
        XCTAssertEqual(splitSummary.bars[3].valueLabel, "19m 30s")
        XCTAssertEqual(splitSummary.bars[4].valueLabel, "5m 30s")

        // Three 45m sessions display 45m on each bar against a 2h 15m total.
        var multi = FocusStatistics()
        for hour in [9, 13, 17] {
            let s = try date(2026, 8, 27, hour, 0)
            multi.recordFocusSession(from: s, to: s.addingTimeInterval(45 * 60), completed: true, calendar: calendar)
        }
        let multiSummary = multi.summary(for: .today, asOf: try date(2026, 8, 27, 18, 0), calendar: calendar)
        XCTAssertEqual(FocusStatistics.formatFocusDuration(multiSummary.totalFocusSeconds), "2h 15m")
        XCTAssertEqual(
            [multiSummary.bars[2].valueLabel, multiSummary.bars[3].valueLabel, multiSummary.bars[4].valueLabel],
            ["45m", "45m", "45m"])
    }

    func testSevenDayAndThirtyDayAxisTooltipAndDateRangeLabels() throws {
        var stats = FocusStatistics()
        let today = try date(2026, 12, 8, 18, 15)
        stats.recordFocusSession(
            from: try date(2026, 12, 8, 17, 0),
            to: try date(2026, 12, 8, 17, 25),
            completed: true,
            calendar: calendar
        )

        let week = stats.summary(for: .sevenDays, asOf: today, calendar: calendar)
        XCTAssertEqual(week.dateRangeLabel, "Dec 2 – Dec 8")
        XCTAssertEqual(week.bars.map(\.axisLabel), ["Wed", "Thu", "Fri", "Sat", "Sun", "Mon", "Tue"])
        XCTAssertEqual(
            week.bars.map(\.tooltipLabel),
            ["Wed, Dec 2", "Thu, Dec 3", "Fri, Dec 4", "Sat, Dec 5", "Sun, Dec 6", "Mon, Dec 7", "Tue, Dec 8"]
        )
        XCTAssertEqual(week.bars.first(where: \.isPeak)?.tooltipLabel, "Tue, Dec 8")

        let month = stats.summary(for: .thirtyDays, asOf: today, calendar: calendar)
        XCTAssertEqual(month.dateRangeLabel, "Nov 9 – Dec 8")
        XCTAssertEqual(
            month.bars.filter(\.showsAxisLabel).map(\.axisLabel),
            ["Nov 9", "Nov 16", "Nov 23", "Nov 30", "Dec 8"]
        )
        XCTAssertEqual(month.bars.first(where: \.isPeak)?.tooltipLabel, "Dec 8")
        XCTAssertEqual(month.bars.first(where: \.isPeak)?.valueLabel, "25m")
    }

    func testExcludesSleepPausesAndCreditsCompletionToTheDayOfLastAwakeSegment() throws {
        var stats = FocusStatistics()
        let start = try date(2026, 8, 27, 23, 0)
        let end = try date(2026, 8, 28, 1, 0)
        let sleep = DateInterval(start: try date(2026, 8, 27, 23, 20), end: end)

        // Awake only on Aug 27 (20m), then asleep past midnight: completed session belongs to Aug 27.
        stats.recordFocusSession(from: start, to: end, completed: true, excluding: [sleep], calendar: calendar)
        let day1 = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        XCTAssertEqual(day1.focusedSeconds, 20 * 60, accuracy: 0.1)
        XCTAssertEqual(day1.completedSessions, 1)
        XCTAssertNil(stats.dailyRecords["2026-08-28"])

        // A sub-millisecond segment starting at exact midnight still credits today, not yesterday.
        let midnight = try date(2026, 8, 28, 0, 0)
        stats.recordFocusSession(
            from: midnight, to: midnight.addingTimeInterval(0.0005), completed: true, calendar: calendar)
        XCTAssertEqual(stats.dailyRecords["2026-08-28"]?.completedSessions, 1)
        XCTAssertEqual(stats.dailyRecords["2026-08-27"]?.completedSessions, 1)

        // Overlapping pauses merge cleanly without double-subtracting.
        let s2Start = try date(2026, 8, 29, 10, 0)
        let s2End = try date(2026, 8, 29, 12, 0)
        stats.recordFocusSession(
            from: s2Start,
            to: s2End,
            completed: true,
            excluding: [
                DateInterval(start: try date(2026, 8, 29, 10, 30), end: try date(2026, 8, 29, 11, 15)),
                DateInterval(start: try date(2026, 8, 29, 11, 0), end: try date(2026, 8, 29, 11, 30)),
            ],
            calendar: calendar
        )
        XCTAssertEqual(stats.dailyRecords["2026-08-29"]?.focusedSeconds ?? 0, 60 * 60, accuracy: 0.1)

        // A session with zero awake seconds adds neither focus time nor a completed session.
        let s3Start = try date(2026, 8, 30, 10, 0)
        let s3End = try date(2026, 8, 30, 11, 0)
        stats.recordFocusSession(
            from: s3Start,
            to: s3End,
            completed: true,
            excluding: [DateInterval(start: s3Start, end: s3End)],
            calendar: calendar
        )
        XCTAssertNil(stats.dailyRecords["2026-08-30"])
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try gmtDate(year, month, day, hour, minute)
    }
}

private struct CorruptStatistics: Encodable {
    let dailyRecords: [String: CorruptDailyRecord]
}

private struct CorruptDailyRecord: Encodable {
    let focusedSeconds: TimeInterval
    let focusedSecondsByHour: [Int: TimeInterval]
    let completedSessions: Int
    let blockedAttemptsByDomain: [String: Int]
    let frictionSaves: Int
}

private struct LegacySavedTimeStatistics: Encodable {
    let dailyRecords: [String: LegacySavedTimeDailyRecord]
    let openBlockedSpans: [String: LegacyBlockedSpan]
}

private struct LegacySavedTimeDailyRecord: Encodable {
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
