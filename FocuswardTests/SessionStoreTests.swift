import XCTest

@testable import Focusward

final class SessionStoreTests: XCTestCase {
    func testPersistsAndClearsSessionStateLocally() throws {
        let defaults = try makeDefaults()
        let store = SessionStore(defaults: defaults)
        let start = Date(timeIntervalSince1970: 1_999_997_300)
        let end = Date(timeIntervalSince1970: 2_000_000_000)

        store.domains = ["youtube.com"]
        store.preferredDurationMinutes = 270
        store.sessionStart = start
        store.sessionEnd = end

        let restored = SessionStore(defaults: defaults)
        XCTAssertEqual(restored.domains, ["youtube.com"])
        XCTAssertEqual(restored.preferredDurationMinutes, 270)
        XCTAssertEqual(restored.sessionStart, start)
        XCTAssertEqual(restored.sessionEnd, end)

        restored.clearSession()
        XCTAssertNil(restored.sessionStart)
        XCTAssertNil(restored.sessionEnd)
        XCTAssertEqual(restored.domains, ["youtube.com"])
        XCTAssertEqual(restored.preferredDurationMinutes, 270)
    }

    func testClearingASessionRemovesTheSavedEarlyEndCooldown() throws {
        let defaults = try makeDefaults()

        defaults.set(2_000_000_000.0, forKey: "earlyEndReadyAt")
        defaults.set(42.0, forKey: "earlyEndRemainingSeconds")

        SessionStore(defaults: defaults).clearSession()

        XCTAssertNil(defaults.object(forKey: "earlyEndReadyAt"))
        XCTAssertNil(defaults.object(forKey: "earlyEndRemainingSeconds"))
    }

    func testPersistsDailyLimitsLocally() throws {
        let defaults = try makeDefaults()
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        var limits = DailyLimits(now: start)
        XCTAssertTrue(
            limits.addSite(
                domain: "youtube.com",
                allowanceMinutes: 30,
                at: start
            )
        )
        limits.setActive(true, at: start)
        XCTAssertTrue(limits.startBreak(for: "youtube.com", minutes: 5, at: start))

        try SessionStore(defaults: defaults).saveDailyLimits(limits)

        XCTAssertEqual(try SessionStore(defaults: defaults).loadDailyLimits(), limits)
    }

    func testMovesUnreadableDailyLimitsToASeparateKey() throws {
        let defaults = try makeDefaults()
        let unreadable = Data("not a property list".utf8)
        defaults.set(unreadable, forKey: "dailyLimits")
        let store = SessionStore(defaults: defaults)

        XCTAssertThrowsError(try store.loadDailyLimits())
        XCTAssertNil(try store.loadDailyLimits())

        try store.saveDailyLimits(DailyLimits(now: Date(timeIntervalSince1970: 2_000_000_000)))
        XCTAssertEqual(defaults.data(forKey: "unreadableDailyLimits"), unreadable)
    }

    func testIgnoresNonFiniteOrOutOfRangeSessionTimestamps() throws {
        let defaults = try makeDefaults()
        let store = SessionStore(defaults: defaults)

        defaults.set(Double.infinity, forKey: "sessionStart")
        defaults.set(1e25, forKey: "sessionEnd")

        XCTAssertNil(store.sessionStart)
        XCTAssertNil(store.sessionEnd)
    }

    func testMigratesLegacyDomainsAndPersistsSessionSiteRules() throws {
        let defaults = try makeDefaults()
        let store = SessionStore(defaults: defaults)
        store.domains = ["youtube.com", "reddit.com"]

        XCTAssertEqual(
            store.sessionSites,
            [
                SessionSite(domain: "reddit.com", isBlocked: true),
                SessionSite(domain: "youtube.com", isBlocked: true),
            ]
        )

        store.sessionSites = [
            SessionSite(domain: "reddit.com", isBlocked: false),
            SessionSite(domain: "youtube.com", isBlocked: true),
        ]

        let restored = SessionStore(defaults: defaults)
        XCTAssertEqual(restored.sessionSites.count, 2)
        XCTAssertEqual(restored.domains, ["youtube.com"])
        XCTAssertEqual(restored.sessionSites.first { $0.domain == "reddit.com" }?.isBlocked, false)
    }

    func testValidatesUnlockFrictionDelayPreference() throws {
        let defaults = try makeDefaults()
        let store = SessionStore(defaults: defaults)

        XCTAssertEqual(store.unlockFrictionDelay, .fifteen)

        store.unlockFrictionDelay = .sixty
        XCTAssertEqual(SessionStore(defaults: defaults).unlockFrictionDelay, .sixty)

        defaults.set(999, forKey: "unlockFrictionSeconds")
        XCTAssertEqual(SessionStore(defaults: defaults).unlockFrictionDelay, .defaultDelay)
    }

    func testPreservesUnreadableSessionSitesAndClampsPreferredDurationOnRead() throws {
        let defaults = try makeDefaults()
        let unreadable = Data("corrupt-sites".utf8)
        defaults.set(unreadable, forKey: "sessionSites")
        defaults.set(["youtube.com"], forKey: "domains")
        defaults.set(FocusDuration.maximumMinutes + 5_000, forKey: "preferredDurationMinutes")

        let store = SessionStore(defaults: defaults)
        XCTAssertEqual(store.sessionSites, [SessionSite(domain: "youtube.com", isBlocked: true)])
        XCTAssertEqual(defaults.data(forKey: "unreadableSessionSites"), unreadable)
        XCTAssertEqual(store.preferredDurationMinutes, FocusDuration.maximumMinutes)
    }

    func testPersistsAndValidatesStatisticsClockFormat() throws {
        let defaults = try makeDefaults()
        let store = SessionStore(defaults: defaults)

        XCTAssertEqual(store.statisticsClockFormat, .twelveHour)

        store.statisticsClockFormat = .twentyFourHour
        XCTAssertEqual(SessionStore(defaults: defaults).statisticsClockFormat, .twentyFourHour)

        defaults.set("invalid", forKey: "statisticsClockFormat")
        XCTAssertEqual(SessionStore(defaults: defaults).statisticsClockFormat, .defaultFormat)
    }

    func testPersistsValidatesAndClearsSessionSleepPausesAndSleepStart() throws {
        let defaults = try makeDefaults()
        let store = SessionStore(defaults: defaults)
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let validPause = DateInterval(start: start.addingTimeInterval(60), duration: 300)
        let tooLongPause = DateInterval(
            start: start.addingTimeInterval(600),
            duration: TimeInterval(FocusDuration.maximumMinutes * 60 + 60)
        )
        let outOfRangeStartPause = DateInterval(start: Date(timeIntervalSince1970: 1e20), duration: 60)

        store.sessionStart = start
        store.sessionEnd = start.addingTimeInterval(3_600)
        store.sessionPauses = [validPause, tooLongPause, outOfRangeStartPause]
        store.sessionSleepStart = start.addingTimeInterval(1_200)

        let restored = SessionStore(defaults: defaults)
        XCTAssertEqual(restored.sessionPauses, [validPause])
        XCTAssertEqual(restored.sessionSleepStart, start.addingTimeInterval(1_200))

        restored.clearSession()
        XCTAssertEqual(restored.sessionPauses, [])
        XCTAssertNil(restored.sessionSleepStart)
    }

}

extension XCTestCase {
    var gmtCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.gmt
        return calendar
    }

    func gmtDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) throws -> Date {
        try XCTUnwrap(
            gmtCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))
        )
    }

    func makeDefaults() throws -> UserDefaults {
        let suiteName = "FocuswardTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        return try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }
}

final class TestClock {
    var date: Date

    init(_ date: Date) {
        self.date = date
    }
}
