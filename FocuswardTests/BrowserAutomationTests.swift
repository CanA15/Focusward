import XCTest

@testable import Focusward

final class BrowserAutomationTests: XCTestCase {
    func testReadsEveryTabURLInWindowAndTabOrder() throws {
        let reply = windows([
            ["https://youtube.com/watch?v=1", "https://example.com"],
            ["https://reddit.com/r/swift"],
        ])

        let snapshots = try AppleEventBrowserAutomation.snapshots(for: .chrome, fromWindowTabURLs: reply)

        XCTAssertEqual(
            snapshots,
            [
                BrowserTabSnapshot(
                    browser: .chrome,
                    target: .windowTab(windowIndex: 1, tabIndex: 1),
                    url: "https://youtube.com/watch?v=1"
                ),
                BrowserTabSnapshot(
                    browser: .chrome,
                    target: .windowTab(windowIndex: 1, tabIndex: 2),
                    url: "https://example.com"
                ),
                BrowserTabSnapshot(
                    browser: .chrome,
                    target: .windowTab(windowIndex: 2, tabIndex: 1),
                    url: "https://reddit.com/r/swift"
                ),
            ]
        )
    }

    func testSkipsTabsWithoutAURLOrWithAnEmptyURLAndKeepsTheTabNumbers() throws {
        let reply = windows([[nil, "", "https://youtube.com"], []])

        let snapshots = try AppleEventBrowserAutomation.snapshots(for: .safari, fromWindowTabURLs: reply)

        XCTAssertEqual(
            snapshots,
            [
                BrowserTabSnapshot(
                    browser: .safari,
                    target: .windowTab(windowIndex: 1, tabIndex: 3),
                    url: "https://youtube.com"
                )
            ]
        )
    }

    func testReadsEveryTabURLAcrossWindowsAndSpacesForArc() throws {
        let reply = windowSpaces([
            [
                ["https://youtube.com/watch?v=1", nil],
                ["https://reddit.com/r/swift"],
            ],
            [],
            [
                ["", "https://example.com"]
            ],
        ])

        let parsed = try AppleEventBrowserAutomation.snapshots(for: .arc, fromWindowSpaceTabURLs: reply)

        XCTAssertEqual(
            parsed.snapshots,
            [
                BrowserTabSnapshot(
                    browser: .arc,
                    target: .windowSpaceTab(windowIndex: 1, spaceIndex: 1, tabIndex: 1),
                    url: "https://youtube.com/watch?v=1"
                ),
                BrowserTabSnapshot(
                    browser: .arc,
                    target: .windowSpaceTab(windowIndex: 1, spaceIndex: 2, tabIndex: 1),
                    url: "https://reddit.com/r/swift"
                ),
                BrowserTabSnapshot(
                    browser: .arc,
                    target: .windowSpaceTab(windowIndex: 3, spaceIndex: 1, tabIndex: 2),
                    url: "https://example.com"
                ),
            ]
        )
        XCTAssertEqual(parsed.emptySpaceWindowIndices, [2])
    }

    func testRejectsAReplyThatIsNotAValidWindowOrSpaceList() {
        XCTAssertThrowsError(
            try AppleEventBrowserAutomation.snapshots(
                for: .safari,
                fromWindowTabURLs: NSAppleEventDescriptor(string: "https://youtube.com")
            )
        )

        let tabNotInAWindowList = NSAppleEventDescriptor.list()
        tabNotInAWindowList.insert(NSAppleEventDescriptor(string: "https://youtube.com"), at: 0)
        XCTAssertThrowsError(
            try AppleEventBrowserAutomation.snapshots(for: .chrome, fromWindowTabURLs: tabNotInAWindowList)
        )

        XCTAssertThrowsError(
            try AppleEventBrowserAutomation.snapshots(
                for: .arc,
                fromWindowSpaceTabURLs: windows([["https://youtube.com"]])
            )
        )
    }

    func testSupportedBrowsersUseExpectedBundleIdentifiersAndNames() {
        XCTAssertEqual(SupportedBrowser.safari.bundleIdentifier, "com.apple.Safari")
        XCTAssertEqual(SupportedBrowser.chrome.bundleIdentifier, "com.google.Chrome")
        XCTAssertEqual(SupportedBrowser.arc.bundleIdentifier, "company.thebrowser.Browser")
        XCTAssertEqual(SupportedBrowser.firefox.bundleIdentifier, "org.mozilla.firefox")
    }

    func testClampsAppleEventElementCountsToSafeBounds() {
        XCTAssertEqual(AppleEventBrowserAutomation.boundedElementCount(-5), 0)
        XCTAssertEqual(AppleEventBrowserAutomation.boundedElementCount(0), 0)
        XCTAssertEqual(AppleEventBrowserAutomation.boundedElementCount(12), 12)
        XCTAssertEqual(
            AppleEventBrowserAutomation.boundedElementCount(Int32.max),
            AppleEventBrowserAutomation.maxElementCount
        )
    }

    func testSpaceScanFallbackSkipsTimeoutsPermissionsAndGoneBrowsers() {
        let timeout = NSError(domain: NSOSStatusErrorDomain, code: Int(errAETimeout))
        let denied = NSError(domain: NSOSStatusErrorDomain, code: Int(errAEEventNotPermitted))
        let gone = NSError(domain: NSOSStatusErrorDomain, code: Int(procNotFound))
        let missing = NSError(domain: NSOSStatusErrorDomain, code: Int(errAENoSuchObject))

        XCTAssertFalse(AppleEventBrowserAutomation.shouldFallbackFromSpaceScan(timeout))
        XCTAssertFalse(AppleEventBrowserAutomation.shouldFallbackFromSpaceScan(denied))
        XCTAssertFalse(AppleEventBrowserAutomation.shouldFallbackFromSpaceScan(gone))
        XCTAssertTrue(AppleEventBrowserAutomation.shouldFallbackFromSpaceScan(missing))
    }

    func testScanCoordinatorDecouplesSlowBrowserFromFastBrowsersAndPicksUpLateCompletion() async {
        let gate = CoordinatorTestGate()
        let safariTab = BrowserTabSnapshot(
            browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: 1), url: "https://youtube.com/"
        )
        let chromeTab = BrowserTabSnapshot(
            browser: .chrome, target: .windowTab(windowIndex: 1, tabIndex: 1), url: "https://reddit.com/"
        )
        let coordinator = BrowserScanCoordinator(
            waitForBudget: { await gate.waitForBudget() },
            scanners: [
                .safari: {
                    await gate.waitForSlowSafari()
                    return [safariTab]
                },
                .chrome: {
                    await gate.markChromeDone()
                    return [chromeTab]
                },
                .arc: { [] },
                .firefox: { [] },
            ]
        )

        // Tick 1: Chrome completes immediately while Safari stays stalled; budget releases the scan.
        let firstScan = Task { await coordinator.scan() }
        await gate.waitUntilChromeDone()
        await gate.releaseBudget()
        let firstResult = await firstScan.value
        XCTAssertEqual(firstResult.tabs, [chromeTab])
        let safariBusyAfterFirst = await coordinator.isBusy(.safari)
        let chromeBusyAfterFirst = await coordinator.isBusy(.chrome)
        XCTAssertTrue(safariBusyAfterFirst)
        XCTAssertFalse(chromeBusyAfterFirst)

        // Tick 2: Safari is still in-flight and skipped without waiting for budget; Chrome still scans.
        let secondResult = await coordinator.scan()
        XCTAssertEqual(secondResult.tabs, [chromeTab])

        // Releasing stalled Safari delivers its late result on the next scan and clears busy state.
        await gate.releaseSlowSafari()
        while await coordinator.isBusy(.safari) {
            await Task.yield()
        }
        let thirdResult = await coordinator.scan()
        XCTAssertEqual(thirdResult.tabs, [safariTab, chromeTab])
        let safariBusyAfterThird = await coordinator.isBusy(.safari)
        XCTAssertFalse(safariBusyAfterThird)
    }

    @MainActor
    func testMonitoringErrorSurfacesAndClearsOnRecoveryAndStop() async throws {
        let browsers = ImmediateScanBrowsers()
        let model = FocuswardModel(
            store: try SessionStore(defaults: makeDefaults()),
            browserAutomation: browsers,
            usage: UsageProbe(frontmostBrowser: { nil }, isUserActive: { false }),
            monitorsBrowsersAutomatically: false,
            calendar: gmtCalendar
        )
        model.addSessionSite("youtube.com")
        model.startSession()

        let error = "Google Chrome: Permission denied."
        await browsers.setScanResult(BrowserScanResult(tabs: [], errors: [error]))
        await model.monitorBrowsers(at: Date())
        XCTAssertEqual(model.monitoringError, error)

        await browsers.setScanResult(BrowserScanResult(tabs: [], errors: []))
        await model.monitorBrowsers(at: Date())
        XCTAssertNil(model.monitoringError)

        await browsers.setScanResult(BrowserScanResult(tabs: [], errors: [error]))
        await model.monitorBrowsers(at: Date())
        XCTAssertEqual(model.monitoringError, error)
        model.endSessionEarly()
        XCTAssertNil(model.monitoringError)
    }

    @MainActor
    func testImmediateScanFiresWhenProtectionStartsWhileMonitorIsIdle() async throws {
        // Block Session starting while monitorTask is in its 1s idle sleep must scan right away.
        let sessionBrowsers = ImmediateScanBrowsers()
        let sessionModel = FocuswardModel(
            store: try SessionStore(defaults: makeDefaults()),
            browserAutomation: sessionBrowsers,
            usage: UsageProbe(frontmostBrowser: { .safari }, isUserActive: { true }),
            monitorsBrowsersAutomatically: true,
            calendar: gmtCalendar
        )
        defer {
            sessionModel.endSessionEarly()
            sessionModel.removeDomain("youtube.com")
        }
        sessionModel.addSessionSite("youtube.com")
        await sessionBrowsers.waitForFrontTabQuery()
        let beforeSession = await sessionBrowsers.scanCount
        XCTAssertEqual(beforeSession, 0)

        let sessionStart = ContinuousClock.now
        sessionModel.startSession()
        await sessionBrowsers.waitForScan()
        XCTAssertLessThan(ContinuousClock.now - sessionStart, .milliseconds(500))

        // Daily Limits turning on while monitorTask is in its 1s idle sleep must also scan right away.
        let dailyBrowsers = ImmediateScanBrowsers()
        let dailyModel = FocuswardModel(
            store: try SessionStore(defaults: makeDefaults()),
            browserAutomation: dailyBrowsers,
            usage: UsageProbe(frontmostBrowser: { .safari }, isUserActive: { true }),
            monitorsBrowsersAutomatically: true,
            calendar: gmtCalendar
        )
        defer {
            dailyModel.setDailyLimitsActive(false)
            dailyModel.removeDailyLimit(for: "reddit.com")
        }
        dailyModel.addDailySite("reddit.com")
        await dailyBrowsers.waitForFrontTabQuery()
        let beforeDaily = await dailyBrowsers.scanCount
        XCTAssertEqual(beforeDaily, 0)

        let dailyStart = ContinuousClock.now
        dailyModel.setDailyLimitsActive(true)
        await dailyBrowsers.waitForScan()
        XCTAssertLessThan(ContinuousClock.now - dailyStart, .milliseconds(500))
    }

    // Browsers reply with "missing value" ('msng') for a tab that has no URL.
    private let missingValue: OSType = 0x6D73_6E67

    private func windows(_ urls: [[String?]]) -> NSAppleEventDescriptor {
        let windowList = NSAppleEventDescriptor.list()
        for tabURLs in urls {
            windowList.insert(tabList(tabURLs), at: 0)
        }
        return windowList
    }

    private func windowSpaces(_ windows: [[[String?]]]) -> NSAppleEventDescriptor {
        let windowList = NSAppleEventDescriptor.list()
        for spaces in windows {
            let spaceList = NSAppleEventDescriptor.list()
            for tabURLs in spaces {
                spaceList.insert(tabList(tabURLs), at: 0)
            }
            windowList.insert(spaceList, at: 0)
        }
        return windowList
    }

    private func tabList(_ urls: [String?]) -> NSAppleEventDescriptor {
        let list = NSAppleEventDescriptor.list()
        for url in urls {
            list.insert(
                url.map { NSAppleEventDescriptor(string: $0) } ?? NSAppleEventDescriptor(typeCode: missingValue),
                at: 0
            )
        }
        return list
    }
}

private actor CoordinatorTestGate {
    private var chromeDone = false
    private var chromeWaiter: CheckedContinuation<Void, Never>?
    private var budgetReleased = false
    private var budgetWaiters: [Int: CheckedContinuation<Void, Never>] = [:]
    private var nextBudgetWaiterID = 0
    private var safariReleased = false
    private var safariWaiter: CheckedContinuation<Void, Never>?

    func markChromeDone() {
        chromeDone = true
        chromeWaiter?.resume()
        chromeWaiter = nil
    }

    func waitUntilChromeDone() async {
        guard !chromeDone else { return }
        await withCheckedContinuation { chromeWaiter = $0 }
    }

    func waitForBudget() async {
        if budgetReleased {
            budgetReleased = false
            return
        }
        let id = nextBudgetWaiterID
        nextBudgetWaiterID &+= 1
        await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                if Task.isCancelled {
                    continuation.resume()
                    return
                }
                budgetWaiters[id] = continuation
            }
        } onCancel: {
            Task { await self.cancelBudgetWaiter(id: id) }
        }
    }

    func releaseBudget() {
        if budgetWaiters.isEmpty {
            budgetReleased = true
            return
        }
        for (_, waiter) in budgetWaiters { waiter.resume() }
        budgetWaiters.removeAll()
    }

    private func cancelBudgetWaiter(id: Int) {
        budgetWaiters.removeValue(forKey: id)?.resume()
    }

    func waitForSlowSafari() async {
        guard !safariReleased else { return }
        await withCheckedContinuation { safariWaiter = $0 }
    }

    func releaseSlowSafari() {
        safariReleased = true
        safariWaiter?.resume()
        safariWaiter = nil
    }
}

private actor ImmediateScanBrowsers: BrowserTabAutomation {
    private(set) var scanCount = 0
    private var frontTabCount = 0
    private var scanResult = BrowserScanResult(tabs: [], errors: [])
    private var frontTabWaiter: CheckedContinuation<Void, Never>?
    private var scanWaiter: CheckedContinuation<Void, Never>?

    func setScanResult(_ result: BrowserScanResult) { scanResult = result }

    func waitForFrontTabQuery() async {
        guard frontTabCount == 0 else { return }
        await withCheckedContinuation { frontTabWaiter = $0 }
    }

    func waitForScan() async {
        guard scanCount == 0 else { return }
        await withCheckedContinuation { scanWaiter = $0 }
    }

    func scan() async -> BrowserScanResult {
        scanCount += 1
        scanWaiter?.resume()
        scanWaiter = nil
        return scanResult
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool { true }

    func frontTabURL(of browser: SupportedBrowser) async -> String? {
        frontTabCount += 1
        frontTabWaiter?.resume()
        frontTabWaiter = nil
        return nil
    }
}
