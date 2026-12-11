import XCTest

@testable import Focusward

@MainActor
final class FocuswardModelTests: XCTestCase {
    func testSessionRedirectsOnlyTheBlockedTabsAcrossAllSupportedBrowsers() async throws {
        let browsers = FakeBrowsers(tabs: [
            BrowserTabSnapshot(
                browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: 1),
                url: "https://www.youtube.com/watch?v=1"),
            BrowserTabSnapshot(
                browser: .chrome, target: .windowTab(windowIndex: 1, tabIndex: 1), url: "https://reddit.com/r/swift"),
            BrowserTabSnapshot(
                browser: .arc, target: .windowSpaceTab(windowIndex: 1, spaceIndex: 1, tabIndex: 1),
                url: "https://m.youtube.com/"),
            BrowserTabSnapshot(
                browser: .firefox, target: .firefoxWindow(processID: 42, windowIndex: 1),
                url: "https://youtube.com/shorts/1"),
            BrowserTabSnapshot(
                browser: .chrome, target: .windowTab(windowIndex: 1, tabIndex: 2), url: "https://example.com/"),
        ])
        let model = try makeModel(browsers: browsers)
        model.addSessionSite("youtube.com")
        model.addSessionSite("reddit.com")
        model.startSession()

        await model.monitorBrowsers(at: Date())

        let redirects = await browsers.redirects
        XCTAssertEqual(redirects.map(\.browser), [.safari, .chrome, .arc, .firefox])
        XCTAssertEqual(
            redirects.map(\.tabURL),
            [
                "https://www.youtube.com/watch?v=1",
                "https://reddit.com/r/swift",
                "https://m.youtube.com/",
                "https://youtube.com/shorts/1",
            ]
        )
        XCTAssertTrue(try XCTUnwrap(redirects.first?.destination.fragment).contains("mode=session"))
        XCTAssertEqual(model.redirectedTabCount, 4)
        XCTAssertEqual(model.automationMessage, "Blocked 4 browser tabs")
    }

    func testScanErrorInOneBrowserDoesNotStopRedirectsInOtherBrowsers() async throws {
        let permissionError =
            "Google Chrome: Permission denied. Allow Focusward in System Settings → Privacy & Security → Automation."
        let browsers = FakeBrowsers(
            tabs: [
                BrowserTabSnapshot(
                    browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: 1), url: "https://youtube.com/")
            ],
            scanErrors: [permissionError]
        )
        let model = try makeModel(browsers: browsers)
        model.addSessionSite("youtube.com")
        model.startSession()

        await model.monitorBrowsers(at: Date())

        let redirects = await browsers.redirects
        XCTAssertEqual(redirects.map(\.browser), [.safari])
        XCTAssertEqual(model.redirectedTabCount, 1)
        XCTAssertEqual(model.automationMessage, permissionError)
    }

    func testRedirectErrorInOneBrowserDoesNotStopRedirectsInOtherBrowsers() async throws {
        let browsers = FakeBrowsers(
            tabs: [
                BrowserTabSnapshot(
                    browser: .arc, target: .windowSpaceTab(windowIndex: 1, spaceIndex: 1, tabIndex: 1),
                    url: "https://youtube.com/1"),
                BrowserTabSnapshot(
                    browser: .firefox, target: .firefoxWindow(processID: 42, windowIndex: 1),
                    url: "https://youtube.com/2"),
            ],
            failingRedirectBrowsers: [.arc]
        )
        let model = try makeModel(browsers: browsers)
        model.addSessionSite("youtube.com")
        model.startSession()

        await model.monitorBrowsers(at: Date())

        let redirects = await browsers.redirects
        XCTAssertEqual(redirects.map(\.browser), [.firefox])
        XCTAssertEqual(model.redirectedTabCount, 1)
        XCTAssertEqual(model.automationMessage, "Arc: Redirect failed")
    }

    func testDailyLimitsRedirectTheBlockedTabs() async throws {
        let browsers = FakeBrowsers(urls: ["https://m.youtube.com/", "https://example.com/"])
        let model = try makeModel(browsers: browsers)
        model.addDailySite("youtube.com")
        model.setDailyLimitsActive(true)

        await model.monitorBrowsers(at: Date())

        let redirects = await browsers.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://m.youtube.com/"])
        XCTAssertTrue(try XCTUnwrap(redirects.first?.destination.fragment).contains("mode=daily"))
        XCTAssertEqual(model.dailyRedirectedTabCount, 1)
        XCTAssertEqual(model.dailyLimitsMessage, "Blocked 1 browser tab")
    }

    func testEndingTheSessionDuringAScanStopsTheRemainingRedirects() async throws {
        let browsers = FakeBrowsers(urls: ["https://youtube.com/1", "https://youtube.com/2"])
        let model = try makeModel(browsers: browsers)
        model.addSessionSite("youtube.com")
        model.startSession()
        await browsers.setOnRedirect { model.endSessionEarly() }

        await model.monitorBrowsers(at: Date())

        let redirects = await browsers.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://youtube.com/1"])
        XCTAssertFalse(model.isSessionActive)
        XCTAssertEqual(model.automationMessage, "Session ended early")
    }

    func testAWebsiteAddedDuringASessionIsBlockedAndEndsItsBreak() async throws {
        let browsers = FakeBrowsers(urls: ["https://youtube.com/", "https://reddit.com/"])
        let model = try makeModel(browsers: browsers)
        model.addDailySite("youtube.com")
        model.setDailyLimitsActive(true)
        try model.startDailyBreak(for: "youtube.com", minutes: 5)
        model.addSessionSite("reddit.com")
        model.startSession()

        model.addSessionSite("youtube.com")
        await model.monitorBrowsers(at: Date())

        XCTAssertEqual(model.domains, ["reddit.com", "youtube.com"])
        XCTAssertNil(model.dailyLimits.site(for: "youtube.com")?.activeBreak)
        let redirects = await browsers.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://youtube.com/", "https://reddit.com/"])
        XCTAssertEqual(model.redirectedTabCount, 2)
    }

    func testReportsTheWholeSecondsLeftInTheSession() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let model = try makeModel(browsers: FakeBrowsers(urls: []), now: { start })
        XCTAssertEqual(model.sessionSecondsLeft(at: start), 0)

        model.addSessionSite("youtube.com")
        model.selectDuration(.preset(25))
        model.startSession()
        let end = try XCTUnwrap(model.sessionEnd)

        XCTAssertEqual(model.sessionSecondsLeft(at: end.addingTimeInterval(-90.5)), 90)
        XCTAssertEqual(model.sessionSecondsLeft(at: end.addingTimeInterval(10)), 0)
    }

    func testReportsSessionProgressFromStartToEnd() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let store = try makeStore()
        let model = makeModel(browsers: FakeBrowsers(urls: []), store: store, now: { start })
        XCTAssertNil(model.sessionProgress(at: start))

        model.addSessionSite("youtube.com")
        model.setCustomDuration(hours: 1, minutes: 0)
        model.startSession()
        let end = try XCTUnwrap(model.sessionEnd)

        XCTAssertEqual(model.sessionStart, start)
        XCTAssertEqual(model.sessionProgress(at: start) ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(model.sessionProgress(at: start.addingTimeInterval(15 * 60)) ?? -1, 0.25, accuracy: 0.001)
        XCTAssertEqual(model.sessionProgress(at: end.addingTimeInterval(60)) ?? -1, 1, accuracy: 0.001)

        let midpoint = start.addingTimeInterval(30 * 60)
        let restored = makeModel(browsers: FakeBrowsers(urls: []), store: store, now: { midpoint })
        XCTAssertEqual(restored.sessionStart, start)
        XCTAssertEqual(restored.sessionProgress(at: midpoint) ?? -1, 0.5, accuracy: 0.001)

        restored.endSessionEarly()
        XCTAssertNil(restored.sessionStart)
        XCTAssertNil(restored.sessionProgress(at: midpoint))

        let legacyStore = try makeStore()
        legacyStore.sessionEnd = end
        let legacyModel = makeModel(browsers: FakeBrowsers(urls: []), store: legacyStore, now: { midpoint })
        XCTAssertNil(legacyModel.sessionProgress(at: midpoint))
    }

    func testSavesAndClampsCustomDurationSelection() throws {
        let store = try makeStore()
        let model = makeModel(browsers: FakeBrowsers(urls: []), store: store)

        model.setCustomDuration(hours: FocusDuration.maximumHours + 10, minutes: 45)
        XCTAssertTrue(model.usesCustomDuration)
        XCTAssertEqual(model.selectedDurationMinutes, FocusDuration.maximumMinutes)

        model.setCustomDuration(hours: 3, minutes: 20)
        let restored = makeModel(browsers: FakeBrowsers(urls: []), store: store)
        XCTAssertTrue(restored.usesCustomDuration)
        XCTAssertEqual(restored.selectedDurationMinutes, 200)
    }

    func testDailyShieldUsesTheMonitoredDateForSessionOverlap() async throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let browsers = FakeBrowsers(urls: ["https://www.youtube.com/"])
        let model = try makeModel(browsers: browsers, now: { start })
        model.addSessionSite("m.youtube.com")
        model.addDailySite("youtube.com")
        model.selectDuration(.preset(25))
        model.setDailyLimitsActive(true)
        model.startSession()

        await model.monitorBrowsers(at: start.addingTimeInterval(10 * 60))
        let duringSession = await browsers.redirects.last
        XCTAssertTrue(try XCTUnwrap(duringSession?.destination.fragment).contains("session=1"))

        await model.monitorBrowsers(at: start.addingTimeInterval(30 * 60))
        let afterSession = await browsers.redirects.last
        XCTAssertFalse(try XCTUnwrap(afterSession?.destination.fragment).contains("session=1"))
    }

    func testIgnoresRequestsThatTheControlsDoNotAllow() throws {
        let model = try makeModel(browsers: FakeBrowsers(urls: []))

        XCTAssertFalse(model.addSessionSite("not a domain"))
        model.startSession()
        XCTAssertFalse(model.addDailySite("not a domain"))
        model.setDailyLimitsActive(true)

        XCTAssertEqual(model.domains, [])
        XCTAssertFalse(model.isSessionActive)
        XCTAssertEqual(model.dailyLimits.sites, [])
        XCTAssertFalse(model.dailyLimits.isActive)
    }

    func testKeepsUnreadableDailyLimitsAndReportsTheError() throws {
        let defaults = try makeDefaults()
        let unreadable = Data("not a property list".utf8)
        defaults.set(unreadable, forKey: "dailyLimits")

        let model = makeModel(browsers: FakeBrowsers(urls: []), store: SessionStore(defaults: defaults))
        XCTAssertEqual(model.dailyLimitsMessage, "Couldn't read saved Daily Limits. A backup was kept.")

        XCTAssertTrue(model.addDailySite("youtube.com"))

        XCTAssertEqual(defaults.data(forKey: "unreadableDailyLimits"), unreadable)
        XCTAssertEqual(try SessionStore(defaults: defaults).loadDailyLimits()?.sites.map(\.domain), ["youtube.com"])
    }

    func testSavesABreakThatEndedWhileFocuswardWasNotRunning() throws {
        let store = try makeStore()
        let breakStart = Date(timeIntervalSince1970: 2_000_000_000)
        var limits = DailyLimits(now: breakStart)
        limits.addSite(domain: "youtube.com", allowanceMinutes: 30, at: breakStart)
        limits.setActive(true, at: breakStart)
        limits.startBreak(for: "youtube.com", minutes: 5, at: breakStart)
        try store.saveDailyLimits(limits)

        let relaunch = breakStart.addingTimeInterval(30 * 60)
        _ = makeModel(browsers: FakeBrowsers(urls: []), store: store, now: { relaunch })

        XCTAssertNil(try store.loadDailyLimits()?.site(for: "youtube.com")?.activeBreak)
    }

    func testSavesABreakThatEndsDuringMonitoring() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let store = try makeStore()
        let model = makeModel(browsers: FakeBrowsers(urls: []), store: store, now: { start })
        model.addDailySite("youtube.com")
        model.setDailyLimitsActive(true)
        try model.startDailyBreak(for: "youtube.com", minutes: 5)

        await model.monitorBrowsers(at: start.addingTimeInterval(6 * 60))

        XCTAssertNil(try store.loadDailyLimits()?.site(for: "youtube.com")?.activeBreak)
    }

    func testPercentEncodesShieldFragmentParameters() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let browsers = FakeBrowsers(urls: ["https://a&mode=daily&left=99.youtube.com/"])
        let model = try makeModel(browsers: browsers, now: { start })
        model.addSessionSite("youtube.com")
        model.startSession()

        await model.monitorBrowsers(at: start)

        let redirects = await browsers.redirects
        let destination = try XCTUnwrap(redirects.first?.destination)
        var parser = URLComponents()
        parser.percentEncodedQuery = try XCTUnwrap(
            URLComponents(url: destination, resolvingAgainstBaseURL: false)?.percentEncodedFragment
        )
        let items = Dictionary(
            uniqueKeysWithValues: (parser.queryItems ?? []).map { ($0.name, $0.value ?? "") }
        )
        XCTAssertEqual(items["mode"], "session")
        XCTAssertNil(items["left"])
        XCTAssertEqual(items["host"], "a&mode=daily&left=99.youtube.com")
    }

    func testTogglingSessionSitesRespectsActiveLockAndOnlyBlocksEnabledSites() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let browsers = FakeBrowsers(urls: ["https://youtube.com/", "https://reddit.com/"])
        let model = try makeModel(browsers: browsers, now: { start })

        model.addSessionSite("youtube.com")
        model.addSessionSite("reddit.com")
        model.setSessionSiteBlocked("reddit.com", isBlocked: false)
        model.setUnlockFrictionDelay(.thirty)

        XCTAssertEqual(model.domains, ["youtube.com"])
        XCTAssertEqual(model.sessionSites.filter { !$0.isBlocked }.map(\.domain), ["reddit.com"])
        XCTAssertEqual(model.unlockFrictionDelay, .thirty)

        model.startSession()
        // Toggles and friction delay stay locked while a session is active.
        model.setSessionSiteBlocked("youtube.com", isBlocked: false)
        model.setUnlockFrictionDelay(.sixty)
        XCTAssertEqual(model.domains, ["youtube.com"])
        XCTAssertEqual(model.unlockFrictionDelay, .thirty)

        await model.monitorBrowsers(at: start)
        let redirects = await browsers.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://youtube.com/"])
    }

    func testLocksFrictionDelayWhileDailyLimitsAreActiveAndIgnoresDuplicateStartSession() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let model = try makeModel(browsers: FakeBrowsers(urls: []), now: { start })

        model.setUnlockFrictionDelay(.sixty)
        model.addDailySite("youtube.com")
        model.setDailyLimitsActive(true)

        // Cannot downgrade friction delay while Daily Limits are active.
        model.setUnlockFrictionDelay(.fifteen)
        XCTAssertEqual(model.unlockFrictionDelay, .sixty)

        // Cannot overwrite an already-active session.
        model.addSessionSite("reddit.com")
        model.selectDuration(.preset(90))
        model.startSession()
        let firstEnd = try XCTUnwrap(model.sessionEnd)

        model.selectDuration(.preset(25))
        model.startSession()
        XCTAssertEqual(model.sessionEnd, firstEnd)
    }
}

extension FocuswardModelTests {
    func testCompleteSessionIfExpiredFinishesSessionIndependentlyOfBrowserScan() throws {
        var currentTime = Date(timeIntervalSince1970: 2_000_000_000)
        let model = try makeModel(browsers: FakeBrowsers(urls: []), now: { currentTime })

        model.addSessionSite("youtube.com")
        model.selectDuration(.preset(25))
        model.startSession()
        XCTAssertTrue(model.isSessionActive)

        // Before expiry, session remains active.
        currentTime = currentTime.addingTimeInterval(24 * 60)
        model.completeSessionIfExpired(at: currentTime)
        XCTAssertTrue(model.isSessionActive)

        // At expiry, the session finishes cleanly without needing monitorBrowsers.
        currentTime = currentTime.addingTimeInterval(60)
        model.completeSessionIfExpired(at: currentTime)
        XCTAssertFalse(model.isSessionActive)
        XCTAssertNil(model.sessionEnd)
        XCTAssertEqual(model.automationMessage, "Session complete")
        XCTAssertEqual(model.lastCompletedSessionMinutes, 25)

        // Calling again is a no-op.
        model.completeSessionIfExpired(at: currentTime.addingTimeInterval(10))
        XCTAssertEqual(model.lastCompletedSessionMinutes, 25)
    }

    func testCountsTheFrontListedWebsiteOnlyWhileSomeoneIsUsingTheMac() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        var currentTime = start
        let usage = FakeUsage()
        let browsers = FakeBrowsers(urls: [])
        let store = try makeStore()
        let model = makeModel(browsers: browsers, store: store, usage: usage.probe, now: { currentTime })
        // Listed but not blocking: an unchecked Block Session website and a website in inactive Daily Limits.
        model.addSessionSite("youtube.com")
        model.setSessionSiteBlocked("youtube.com", isBlocked: false)
        model.addDailySite("reddit.com")
        XCTAssertEqual(model.trackedWebsites, ["reddit.com", "youtube.com"])

        func sample(_ seconds: Int) async {
            for _ in 0..<seconds {
                await model.monitorBrowsers(at: currentTime)
                currentTime = currentTime.addingTimeInterval(1)
            }
        }

        // 10 seconds on m.youtube.com count for youtube.com, as one visit.
        await browsers.setFrontURL("https://m.youtube.com/watch?v=1", for: .chrome)
        await sample(10)
        // Idle without input: nothing counts after the last active sample.
        usage.isActive = false
        await sample(5)
        // Another app in front, then an unlisted website: nothing counts.
        usage.isActive = true
        usage.browser = nil
        await sample(5)
        usage.browser = .chrome
        await browsers.setFrontURL("https://example.com/", for: .chrome)
        await sample(5)
        // reddit.com for 4 seconds, then back to youtube.com within a minute: the same youtube.com visit.
        await browsers.setFrontURL("https://www.reddit.com/r/swift", for: .chrome)
        await sample(4)
        await browsers.setFrontURL("https://youtube.com/", for: .chrome)
        await sample(3)
        model.stopCountingWebsiteTime()

        // The last sample before stopping has no next sample to close it, so it adds nothing.
        let summary = model.statisticsSummary(for: .sevenDays, at: currentTime)
        XCTAssertEqual(summary.websites.map(\.domain), ["youtube.com", "reddit.com"])
        XCTAssertEqual(summary.websites.map(\.seconds), [12, 4])
        XCTAssertEqual(summary.websites.map(\.visits), [1, 1])

        // Stopping saved the time, so a relaunch shows it.
        let restored = makeModel(browsers: FakeBrowsers(urls: []), store: store, now: { currentTime })
        XCTAssertEqual(restored.statisticsSummary(for: .sevenDays, at: currentTime).totalSeconds, 16, accuracy: 0.1)
    }

    func testDoesNotCountBlockedTimeAndStopsCountingAtSleep() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        var currentTime = start
        let usage = FakeUsage()
        let browsers = FakeBrowsers(urls: [])
        let model = makeModel(browsers: browsers, store: try makeStore(), usage: usage.probe, now: { currentTime })
        model.addSessionSite("youtube.com")
        model.addSessionSite("reddit.com")
        model.setSessionSiteBlocked("reddit.com", isBlocked: false)
        await browsers.setFrontURL("https://youtube.com/", for: .safari)
        usage.browser = .safari

        // During a Block Session, the blocked youtube.com isn't time on it. The unchecked reddit.com still counts.
        model.startSession()
        for _ in 0..<3 {
            await model.monitorBrowsers(at: currentTime)
            currentTime = currentTime.addingTimeInterval(1)
        }
        await browsers.setFrontURL("https://reddit.com/", for: .safari)
        for _ in 0..<3 {
            await model.monitorBrowsers(at: currentTime)
            currentTime = currentTime.addingTimeInterval(1)
        }

        // Sleep ends the stretch: the hours asleep never count.
        model.handleSystemSleep(at: currentTime)
        currentTime = currentTime.addingTimeInterval(3 * 3_600)
        model.handleSystemWake(at: currentTime)
        await model.monitorBrowsers(at: currentTime)
        await model.monitorBrowsers(at: currentTime.addingTimeInterval(1))

        let summary = model.statisticsSummary(for: .sevenDays, at: currentTime.addingTimeInterval(1))
        XCTAssertEqual(summary.websites.map(\.domain), ["reddit.com"])
        XCTAssertEqual(summary.totalSeconds, 3, accuracy: 0.1)
        XCTAssertEqual(summary.websites.first?.visits, 2)
    }

    func testDeduplicatesBlockedVisitsAcrossRapidPollsStuckTabsAndSlowReplies() async throws {
        var currentTime = Date(timeIntervalSince1970: 2_000_000_000)
        let start = currentTime
        let tab1 = BrowserTabSnapshot(
            browser: .firefox,
            target: .firefoxWindow(processID: 42, windowIndex: 1),
            url: "https://www.youtube.com/watch?v=1"
        )
        let tab2 = BrowserTabSnapshot(
            browser: .chrome,
            target: .windowTab(windowIndex: 1, tabIndex: 2),
            url: "https://youtube.com/"
        )
        let browsers = FakeBrowsers(tabs: [tab1])
        let model = try makeModel(browsers: browsers, now: { currentTime })
        model.addSessionSite("youtube.com")
        model.startSession()

        // Ten consecutive 500 ms polls on a stuck tab still redirect, but count as one blocked visit.
        for step in 0..<10 {
            currentTime = start.addingTimeInterval(Double(step) * 0.5)
            await model.monitorBrowsers(at: currentTime)
        }
        XCTAssertEqual(model.redirectedTabCount, 10)
        XCTAssertEqual(model.statisticsSummary(for: .today, at: currentTime).totalBlockedAttempts, 1)

        // A slow redirect reply taking 4s refreshes the timestamp so the next 500 ms poll does not double-count.
        await browsers.setOnRedirect { currentTime = currentTime.addingTimeInterval(4.0) }
        currentTime = start.addingTimeInterval(5.0)
        await model.monitorBrowsers(at: currentTime)
        await browsers.setOnRedirect {}
        currentTime = currentTime.addingTimeInterval(0.5)
        await model.monitorBrowsers(at: currentTime)
        XCTAssertEqual(model.statisticsSummary(for: .today, at: currentTime).totalBlockedAttempts, 1)

        // Opening a second tab while the first is still stuck counts as a new visit.
        await browsers.setTabs([tab1, tab2])
        currentTime = currentTime.addingTimeInterval(0.5)
        await model.monitorBrowsers(at: currentTime)
        XCTAssertEqual(model.statisticsSummary(for: .today, at: currentTime).totalBlockedAttempts, 2)

        // After the cooldown passes, a later return in the same tab counts as another visit.
        await browsers.setTabs([tab1])
        currentTime = currentTime.addingTimeInterval(10.0)
        await model.monitorBrowsers(at: currentTime)
        XCTAssertEqual(model.statisticsSummary(for: .today, at: currentTime).totalBlockedAttempts, 3)
    }

    func testCountsSimultaneousOpenTabsOfSameDomainAsOneVisitPerScan() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let browsers = FakeBrowsers(tabs: [
            BrowserTabSnapshot(
                browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: 1), url: "https://www.youtube.com/1"),
            BrowserTabSnapshot(
                browser: .chrome, target: .windowTab(windowIndex: 1, tabIndex: 1), url: "https://m.youtube.com/2"),
            BrowserTabSnapshot(
                browser: .arc, target: .windowSpaceTab(windowIndex: 1, spaceIndex: 1, tabIndex: 1),
                url: "https://youtube.com/3"),
            BrowserTabSnapshot(
                browser: .chrome, target: .windowTab(windowIndex: 1, tabIndex: 2), url: "https://reddit.com/"),
        ])
        let model = try makeModel(browsers: browsers, now: { start })
        model.addSessionSite("youtube.com")
        model.addSessionSite("reddit.com")
        model.startSession()

        await model.monitorBrowsers(at: start)
        await model.monitorBrowsers(at: start.addingTimeInterval(0.5))

        let summary = model.statisticsSummary(for: .today, at: start.addingTimeInterval(1))
        XCTAssertEqual(model.redirectedTabCount, 8)
        XCTAssertEqual(summary.totalBlockedAttempts, 2)
        XCTAssertEqual(
            model.statistics.dailyRecords.values.first?.blockedAttemptsByDomain,
            ["reddit.com": 1, "youtube.com": 1]
        )
    }

    func testExcludesSystemSleepFromLiveAndBadgeSessionTime() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        var currentTime = start
        let model = makeModel(browsers: FakeBrowsers(urls: []), store: try makeStore(), now: { currentTime })

        model.addSessionSite("youtube.com")
        model.selectDuration(.preset(90))
        model.startSession()

        // Awake 20m, asleep 40m, awake 30m -> 50m focused total.
        currentTime = start.addingTimeInterval(20 * 60)
        model.handleSystemSleep(at: currentTime)
        XCTAssertEqual(model.sessionFocusedSeconds(at: start.addingTimeInterval(45 * 60)), 20 * 60)

        currentTime = start.addingTimeInterval(60 * 60)
        model.handleSystemWake(at: currentTime)
        XCTAssertEqual(model.sessionFocusedSeconds(at: start.addingTimeInterval(75 * 60)), 35 * 60)

        currentTime = start.addingTimeInterval(90 * 60)
        model.completeSessionIfExpired(at: currentTime)
        XCTAssertEqual(model.lastCompletedSessionMinutes, 50)
    }

    func testSleepingPastExpiryAndMidSessionRelaunchExcludeSleep() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let store = try makeStore()
        let model = makeModel(browsers: FakeBrowsers(urls: []), store: store, now: { start })
        model.addSessionSite("youtube.com")
        model.selectDuration(.preset(120))
        model.startSession()
        model.handleSystemSleep(at: start.addingTimeInterval(15 * 60))

        // Relaunch mid-session closes the pause up to relaunch time.
        let midRelaunch = start.addingTimeInterval(45 * 60)
        let midRestored = makeModel(browsers: FakeBrowsers(urls: []), store: store, now: { midRelaunch })
        XCTAssertTrue(midRestored.isSessionActive)
        XCTAssertEqual(midRestored.sessionFocusedSeconds(at: midRelaunch), 15 * 60)
        XCTAssertEqual(midRestored.sessionFocusedSeconds(at: start.addingTimeInterval(65 * 60)), 35 * 60)

        // Relaunching after sleeping past expiry ends the session.
        let expiredStore = try makeStore()
        let expiredModel = makeModel(browsers: FakeBrowsers(urls: []), store: expiredStore, now: { start })
        expiredModel.addSessionSite("youtube.com")
        expiredModel.selectDuration(.preset(120))
        expiredModel.startSession()
        expiredModel.handleSystemSleep(at: start.addingTimeInterval(15 * 60))

        let wakeTime = start.addingTimeInterval(4 * 3_600)
        let restored = makeModel(browsers: FakeBrowsers(urls: []), store: expiredStore, now: { wakeTime })
        XCTAssertFalse(restored.isSessionActive)
        XCTAssertNil(restored.sessionSleepStart)

        // Waking while running counts only the awake time for the badge.
        expiredModel.handleSystemWake(at: wakeTime)
        XCTAssertFalse(expiredModel.isSessionActive)
        XCTAssertEqual(expiredModel.lastCompletedSessionMinutes, 15)
    }

    func testRejectsOverlappingSessionRulesAndAttributesLegacyOverlapsToBroadestRule() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let model = try makeModel(browsers: FakeBrowsers(urls: []), now: { start })

        XCTAssertTrue(model.addSessionSite("youtube.com"))
        XCTAssertEqual(model.overlappingSessionSite(for: "m.youtube.com")?.domain, "youtube.com")
        XCTAssertFalse(model.addSessionSite("m.youtube.com"))
        XCTAssertNil(model.overlappingSessionSite(for: "youtube.com"))

        // Legacy stores with both m.youtube.com and a disabled youtube.com still re-enable exact match youtube.com
        // and attribute blocked visits to the broadest matching rule (youtube.com).
        let legacyStore = try makeStore()
        legacyStore.sessionSites = [
            SessionSite(domain: "m.youtube.com", isBlocked: true),
            SessionSite(domain: "youtube.com", isBlocked: false),
        ]
        let browsers = FakeBrowsers(urls: ["https://m.youtube.com/watch?v=1"])
        let legacyModel = makeModel(browsers: browsers, store: legacyStore, now: { start })
        XCTAssertNil(legacyModel.overlappingSessionSite(for: "youtube.com"))
        XCTAssertTrue(legacyModel.addSessionSite("youtube.com"))

        legacyModel.startSession()
        await legacyModel.monitorBrowsers(at: start)

        XCTAssertEqual(
            legacyModel.statistics.dailyRecords.values.first?.blockedAttemptsByDomain, ["youtube.com": 1])
        XCTAssertEqual(legacyModel.statisticsSummary(for: .today, at: start).totalBlockedAttempts, 1)
    }

    private func makeModel(
        browsers: FakeBrowsers,
        now: @escaping () -> Date = { Date() }
    ) throws -> FocuswardModel {
        try makeModel(browsers: browsers, store: makeStore(), now: now)
    }

    // Without a probe, no browser is in front, so tests that don't check time on websites never count any.
    private func makeModel(
        browsers: FakeBrowsers,
        store: SessionStore,
        usage: UsageProbe = UsageProbe(frontmostBrowser: { nil }, isUserActive: { false }),
        now: @escaping () -> Date = { Date() }
    ) -> FocuswardModel {
        FocuswardModel(
            store: store,
            browserAutomation: browsers,
            usage: usage,
            monitorsBrowsersAutomatically: false,
            now: now
        )
    }

    private func makeStore() throws -> SessionStore {
        try SessionStore(defaults: makeDefaults())
    }
}

@MainActor
private final class FakeUsage {
    var browser: SupportedBrowser? = .chrome
    var isActive = true

    var probe: UsageProbe {
        UsageProbe(frontmostBrowser: { self.browser }, isUserActive: { self.isActive })
    }
}

private actor FakeBrowsers: BrowserTabAutomation {
    struct Redirect: Sendable {
        let browser: SupportedBrowser
        let tabURL: String
        let destination: URL
    }

    private var openTabs: [BrowserTabSnapshot]
    private let scanErrors: [String]
    private let failingRedirectBrowsers: Set<SupportedBrowser>
    private(set) var redirects: [Redirect] = []
    private var onRedirect: (@MainActor @Sendable () -> Void)?
    private var frontURLs: [SupportedBrowser: String] = [:]

    init(
        tabs: [BrowserTabSnapshot],
        scanErrors: [String] = [],
        failingRedirectBrowsers: Set<SupportedBrowser> = []
    ) {
        self.openTabs = tabs
        self.scanErrors = scanErrors
        self.failingRedirectBrowsers = failingRedirectBrowsers
    }

    init(urls: [String]) {
        self.openTabs = urls.enumerated().map { index, url in
            BrowserTabSnapshot(browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: index + 1), url: url)
        }
        self.scanErrors = []
        self.failingRedirectBrowsers = []
    }

    func scan() -> BrowserScanResult {
        BrowserScanResult(tabs: openTabs, errors: scanErrors)
    }

    func setOnRedirect(_ action: @escaping @MainActor @Sendable () -> Void) {
        onRedirect = action
    }

    func setTabs(_ tabs: [BrowserTabSnapshot]) {
        openTabs = tabs
    }

    func setFrontURL(_ url: String?, for browser: SupportedBrowser) {
        frontURLs[browser] = url
    }

    func frontTabURL(of browser: SupportedBrowser) -> String? {
        frontURLs[browser]
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool {
        if failingRedirectBrowsers.contains(tab.browser) {
            throw BrowserAutomationError.execution(browser: tab.browser, message: "Redirect failed")
        }
        redirects.append(Redirect(browser: tab.browser, tabURL: tab.url, destination: destination))
        await onRedirect?()
        return true
    }
}
