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
