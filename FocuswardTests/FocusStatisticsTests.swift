import XCTest
@testable import Focusward

final class FocusStatisticsTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.gmt
        return calendar
    }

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

        stats.recordFocusSession(from: priorWeekDay, to: priorWeekDay.addingTimeInterval(2 * 3_600), completed: true, calendar: calendar)
        stats.recordFocusSession(from: yesterday, to: yesterday.addingTimeInterval(3 * 3_600), completed: true, calendar: calendar)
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

    func testSavedTimeRunsFromTheFirstBlockedAttemptUntilTheBlockLifts() throws {
        var stats = FocusStatistics()
        let attempt = try date(2026, 8, 27, 10, 0)
        let sessionEnd = try date(2026, 8, 27, 11, 0)

        stats.recordBlockedAttempt(domain: "x.com", at: attempt, calendar: calendar)
        stats.beginBlockedSpan(domain: "x.com", source: .session, at: attempt, until: sessionEnd, calendar: calendar)
        stats.recordBlockedAttempt(domain: "x.com", at: attempt.addingTimeInterval(20 * 60), calendar: calendar)
        stats.beginBlockedSpan(
            domain: "x.com",
            source: .session,
            at: attempt.addingTimeInterval(20 * 60),
            until: sessionEnd,
            calendar: calendar
        )

        let live = stats.summary(for: .today, asOf: attempt.addingTimeInterval(30 * 60), calendar: calendar)
        XCTAssertEqual(live.topBlockedWebsites.first?.attempts, 2)
        XCTAssertEqual(live.topBlockedWebsites.first?.savedSeconds ?? 0, 30 * 60, accuracy: 0.1)

        // The summary is read-only. The open span keeps running until the block lifts.
        XCTAssertEqual(stats.openBlockedSpans.count, 1)

        XCTAssertTrue(stats.endBlockedSpans(source: .session, at: attempt.addingTimeInterval(45 * 60), calendar: calendar))
        XCTAssertTrue(stats.openBlockedSpans.isEmpty)
        let later = stats.summary(for: .today, asOf: try date(2026, 8, 27, 18, 0), calendar: calendar)
        XCTAssertEqual(later.topBlockedWebsites.first?.savedSeconds ?? 0, 45 * 60, accuracy: 0.1)
    }

    func testSavedTimeStopsAtTheBlockEndAndSplitsAtMidnight() throws {
        var stats = FocusStatistics()
        let dailyAttempt = try date(2026, 8, 27, 23, 30)
        let midnight = try date(2026, 8, 28, 0, 0)
        let sessionAttempt = try date(2026, 8, 27, 23, 15)
        let sessionEnd = try date(2026, 8, 28, 1, 0)

        stats.beginBlockedSpan(domain: "youtube.com", source: .dailyLimit, at: dailyAttempt, until: midnight, calendar: calendar)
        stats.beginBlockedSpan(domain: "x.com", source: .session, at: sessionAttempt, until: sessionEnd, calendar: calendar)

        // Focusward checks again long after both blocks ended. Each span ends at its own block end.
        XCTAssertTrue(stats.settleBlockedSpans(at: try date(2026, 8, 28, 9, 0), calendar: calendar))
        XCTAssertTrue(stats.openBlockedSpans.isEmpty)

        let day1 = try XCTUnwrap(stats.dailyRecords["2026-08-27"])
        let day2 = try XCTUnwrap(stats.dailyRecords["2026-08-28"])
        XCTAssertEqual(day1.savedSecondsByDomain["youtube.com"] ?? 0, 30 * 60, accuracy: 0.1)
        XCTAssertNil(day2.savedSecondsByDomain["youtube.com"])
        XCTAssertEqual(day1.savedSecondsByDomain["x.com"] ?? 0, 45 * 60, accuracy: 0.1)
        XCTAssertEqual(day2.savedSecondsByDomain["x.com"] ?? 0, 60 * 60, accuracy: 0.1)
    }

    func testASessionTakingOverADailyLimitBlockDoesNotCountTimeTwice() throws {
        var stats = FocusStatistics()
        let dailyAttempt = try date(2026, 8, 27, 10, 0)
        let sessionAttempt = try date(2026, 8, 27, 11, 0)

        stats.beginBlockedSpan(
            domain: "youtube.com",
            source: .dailyLimit,
            at: dailyAttempt,
            until: try date(2026, 8, 28, 0, 0),
            calendar: calendar
        )
        stats.beginBlockedSpan(
            domain: "youtube.com",
            source: .session,
            at: sessionAttempt,
            until: try date(2026, 8, 27, 12, 0),
            calendar: calendar
        )
        XCTAssertEqual(stats.openBlockedSpans["youtube.com"]?.source, .session)

        stats.recordBlockedAttempt(domain: "youtube.com", at: sessionAttempt, calendar: calendar)
        let summary = stats.summary(for: .today, asOf: try date(2026, 8, 27, 12, 30), calendar: calendar)
        XCTAssertEqual(summary.topBlockedWebsites.first?.savedSeconds ?? 0, 2 * 3_600, accuracy: 0.1)
    }

    func testDoesNotInventSavedTimeForBlockedAttempts() throws {
        var stats = FocusStatistics()
        let now = try date(2026, 8, 27, 14, 0)
        stats.recordBlockedAttempt(domain: "linkedin.com", at: now, calendar: calendar)
        stats.recordBlockedAttempt(domain: "linkedin.com", at: now, calendar: calendar)

        let summary = stats.summary(for: .today, asOf: now, calendar: calendar)
        XCTAssertEqual(summary.topBlockedWebsites.first?.attempts, 2)
        XCTAssertEqual(summary.topBlockedWebsites.first?.savedSeconds, 0)
    }

    func testDecodesStatisticsWithoutSpansAndDropsInvalidSpans() throws {
        let legacy = CorruptStatistics(dailyRecords: [
            "2026-08-27": CorruptDailyRecord(
                focusedSeconds: 600,
                focusedSecondsByHour: [10: 600],
                completedSessions: 1,
                blockedAttemptsByDomain: ["x.com": 2],
                frictionSaves: 0
            ),
        ])
        let legacyDecoded = try PropertyListDecoder().decode(
            FocusStatistics.self,
            from: try PropertyListEncoder().encode(legacy)
        )
        XCTAssertEqual(legacyDecoded.dailyRecords["2026-08-27"]?.blockedAttemptsByDomain, ["x.com": 2])
        XCTAssertTrue(legacyDecoded.openBlockedSpans.isEmpty)

        let since = try date(2026, 8, 27, 10, 0)
        let stats = FocusStatistics(openBlockedSpans: [
            "https://www.YouTube.com/watch": BlockedSpan(since: since, until: since.addingTimeInterval(600), source: .session),
            "x.com": BlockedSpan(since: since, until: since.addingTimeInterval(-60), source: .dailyLimit),
            "reddit.com": BlockedSpan(
                since: since,
                until: since.addingTimeInterval(FocusStatistics.maxBlockedSpanSeconds + 1),
                source: .session
            ),
        ])
        let decoded = try PropertyListDecoder().decode(
            FocusStatistics.self,
            from: try PropertyListEncoder().encode(stats)
        )
        XCTAssertEqual(Array(decoded.openBlockedSpans.keys), ["youtube.com"])
        XCTAssertEqual(decoded, stats)
    }

    func testFormatsSavedTimeWithSecondsUnderAMinute() {
        XCTAssertEqual(FocusStatistics.formatSavedDuration(0), "0s")
        XCTAssertEqual(FocusStatistics.formatSavedDuration(.nan), "0s")
        XCTAssertEqual(FocusStatistics.formatSavedDuration(42.9), "42s")
        XCTAssertEqual(FocusStatistics.formatSavedDuration(60), "1m")
        XCTAssertEqual(FocusStatistics.formatSavedDuration(3_725), "1h 2m")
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
        let suiteName = "FocuswardTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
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
        for offset in 0 ..< 120 {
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
        XCTAssertEqual(FocusStatistics.formatBarHours(.nan), "0h")
        XCTAssertEqual(FocusStatistics.formatBarHours(.infinity), "0h")
    }

    func testFormatsTodayBarsInTwelveHourAndTwentyFourHourClockFormats() throws {
        let stats = FocusStatistics()
        let today = try date(2026, 8, 27, 15, 0)

        let twelveHour = stats.summary(for: .today, asOf: today, clockFormat: .twelveHour, calendar: calendar)
        XCTAssertEqual(twelveHour.bars.map(\.axisLabel), ["12 AM", "4 AM", "8 AM", "12 PM", "4 PM", "8 PM"])

        let twentyFourHour = stats.summary(for: .today, asOf: today, clockFormat: .twentyFourHour, calendar: calendar)
        XCTAssertEqual(twentyFourHour.bars.map(\.axisLabel), ["00:00", "04:00", "08:00", "12:00", "16:00", "20:00"])
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(
            calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
        )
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
