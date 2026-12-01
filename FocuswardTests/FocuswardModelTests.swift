import XCTest
@testable import Focusward

@MainActor
final class FocuswardModelTests: XCTestCase {
    func testSessionRedirectsOnlyTheBlockedTabs() async throws {
        let safari = FakeSafari(urls: ["https://www.youtube.com/watch?v=1", "https://example.com/"])
        let model = try makeModel(safari: safari)
        model.draftDomain = "youtube.com"
        model.addDraftDomain()
        model.startSession()

        await model.monitorSafari(at: Date())

        let redirects = await safari.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://www.youtube.com/watch?v=1"])
        XCTAssertTrue(try XCTUnwrap(redirects.first?.destination.fragment).contains("mode=session"))
        XCTAssertEqual(model.redirectedTabCount, 1)
        XCTAssertEqual(model.automationMessage, "Blocked 1 Safari tab")
    }

    func testDailyLimitsRedirectTheBlockedTabs() async throws {
        let safari = FakeSafari(urls: ["https://m.youtube.com/", "https://example.com/"])
        let model = try makeModel(safari: safari)
        model.dailyDraftDomain = "youtube.com"
        model.addDailyDraftSite()
        model.setDailyLimitsActive(true)

        await model.monitorSafari(at: Date())

        let redirects = await safari.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://m.youtube.com/"])
        XCTAssertTrue(try XCTUnwrap(redirects.first?.destination.fragment).contains("mode=daily"))
        XCTAssertEqual(model.dailyRedirectedTabCount, 1)
    }

    func testEndingTheSessionDuringAScanStopsTheRemainingRedirects() async throws {
        let safari = FakeSafari(urls: ["https://youtube.com/1", "https://youtube.com/2"])
        let model = try makeModel(safari: safari)
        model.draftDomain = "youtube.com"
        model.addDraftDomain()
        model.startSession()
        await safari.setOnRedirect { model.endSessionEarly() }

        await model.monitorSafari(at: Date())

        let redirects = await safari.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://youtube.com/1"])
        XCTAssertFalse(model.isSessionActive)
        XCTAssertEqual(model.automationMessage, "Session ended early")
    }

    func testAWebsiteAddedDuringASessionIsBlockedAndEndsItsBreak() async throws {
        let safari = FakeSafari(urls: ["https://youtube.com/", "https://reddit.com/"])
        let model = try makeModel(safari: safari)
        model.dailyDraftDomain = "youtube.com"
        model.addDailyDraftSite()
        model.setDailyLimitsActive(true)
        try model.startDailyBreak(for: "youtube.com", minutes: 5)
        model.draftDomain = "reddit.com"
        model.addDraftDomain()
        model.startSession()

        model.draftDomain = "youtube.com"
        model.addDraftDomain()
        await model.monitorSafari(at: Date())

        XCTAssertEqual(model.domains, ["reddit.com", "youtube.com"])
        XCTAssertNil(model.dailyLimits.site(for: "youtube.com")?.activeBreak)
        let redirects = await safari.redirects
        XCTAssertEqual(redirects.map(\.tabURL), ["https://youtube.com/", "https://reddit.com/"])
        XCTAssertEqual(model.redirectedTabCount, 2)
    }

    func testReportsTheWholeSecondsLeftInTheSession() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let model = try makeModel(safari: FakeSafari(urls: []), now: { start })
        XCTAssertEqual(model.sessionSecondsLeft(at: start), 0)

        model.draftDomain = "youtube.com"
        model.addDraftDomain()
        model.selectDuration(.preset(25))
        model.startSession()
        let end = try XCTUnwrap(model.sessionEnd)

        XCTAssertEqual(model.sessionSecondsLeft(at: end.addingTimeInterval(-90.5)), 90)
        XCTAssertEqual(model.sessionSecondsLeft(at: end.addingTimeInterval(10)), 0)
    }

    func testReportsSessionProgressFromStartToEnd() throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let store = try makeStore()
        let model = makeModel(safari: FakeSafari(urls: []), store: store, now: { start })
        XCTAssertNil(model.sessionProgress(at: start))

        model.draftDomain = "youtube.com"
        model.addDraftDomain()
        model.selectDuration(.preset(60))
        model.startSession()
        let end = try XCTUnwrap(model.sessionEnd)

        XCTAssertEqual(model.sessionStart, start)
        XCTAssertEqual(model.sessionProgress(at: start) ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(model.sessionProgress(at: start.addingTimeInterval(15 * 60)) ?? -1, 0.25, accuracy: 0.001)
        XCTAssertEqual(model.sessionProgress(at: end.addingTimeInterval(60)) ?? -1, 1, accuracy: 0.001)

        let midpoint = start.addingTimeInterval(30 * 60)
        let restored = makeModel(safari: FakeSafari(urls: []), store: store, now: { midpoint })
        XCTAssertEqual(restored.sessionStart, start)
        XCTAssertEqual(restored.sessionProgress(at: midpoint) ?? -1, 0.5, accuracy: 0.001)

        restored.endSessionEarly()
        XCTAssertNil(restored.sessionStart)
        XCTAssertNil(restored.sessionProgress(at: midpoint))

        let legacyStore = try makeStore()
        legacyStore.sessionEnd = end
        let legacyModel = makeModel(safari: FakeSafari(urls: []), store: legacyStore, now: { midpoint })
        XCTAssertNil(legacyModel.sessionProgress(at: midpoint))
    }

    func testSavesAndClampsCustomDurationSelection() throws {
        let store = try makeStore()
        let model = makeModel(safari: FakeSafari(urls: []), store: store)

        model.selectDuration(.custom)
        model.setCustomHours(FocusDuration.maximumHours + 10)
        model.setCustomMinutes(45)

        XCTAssertTrue(model.usesCustomDuration)
        XCTAssertEqual(model.customHours, FocusDuration.maximumHours)
        XCTAssertEqual(model.customMinutes, 0)
        XCTAssertEqual(model.selectedDurationMinutes, FocusDuration.maximumMinutes)

        model.setCustomHours(3)
        model.setCustomMinutes(20)
        let restored = makeModel(safari: FakeSafari(urls: []), store: store)
        XCTAssertTrue(restored.usesCustomDuration)
        XCTAssertEqual(restored.customHours, 3)
        XCTAssertEqual(restored.customMinutes, 20)
    }

    func testTheSessionMessageHasPriorityInTheProtectionStatus() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let model = try makeModel(safari: FakeSafari(urls: ["https://reddit.com/"]), now: { start })
        model.draftDomain = "reddit.com"
        model.addDraftDomain()
        model.dailyDraftDomain = "youtube.com"
        model.addDailyDraftSite()
        XCTAssertEqual(model.protectionStatusMessage, "Ready")

        model.setDailyLimitsActive(true)
        XCTAssertEqual(model.protectionStatusMessage, "Starting Safari monitoring…")

        model.startSession()
        await model.monitorSafari(at: start)
        XCTAssertEqual(model.dailyLimitsMessage, "Safari monitoring active")
        XCTAssertEqual(model.protectionStatusMessage, "Blocked 1 Safari tab")
    }

    func testDailyShieldUsesTheMonitoredDateForSessionOverlap() async throws {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let safari = FakeSafari(urls: ["https://www.youtube.com/"])
        let model = try makeModel(safari: safari, now: { start })
        model.draftDomain = "m.youtube.com"
        model.addDraftDomain()
        model.dailyDraftDomain = "youtube.com"
        model.addDailyDraftSite()
        model.selectDuration(.preset(25))
        model.setDailyLimitsActive(true)
        model.startSession()

        await model.monitorSafari(at: start.addingTimeInterval(10 * 60))
        let duringSession = await safari.redirects.last
        XCTAssertTrue(try XCTUnwrap(duringSession?.destination.fragment).contains("session=1"))

        await model.monitorSafari(at: start.addingTimeInterval(30 * 60))
        let afterSession = await safari.redirects.last
        XCTAssertFalse(try XCTUnwrap(afterSession?.destination.fragment).contains("session=1"))
    }

    func testIgnoresRequestsThatTheControlsDoNotAllow() throws {
        let model = try makeModel(safari: FakeSafari(urls: []))

        model.draftDomain = "not a domain"
        model.addDraftDomain()
        model.startSession()
        model.dailyDraftDomain = "not a domain"
        model.addDailyDraftSite()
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

        let model = makeModel(safari: FakeSafari(urls: []), store: SessionStore(defaults: defaults))
        XCTAssertEqual(model.dailyLimitsMessage, "Focusward could not read the saved Daily Limits. It kept a copy of the data.")

        model.dailyDraftDomain = "youtube.com"
        model.addDailyDraftSite()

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
        _ = makeModel(safari: FakeSafari(urls: []), store: store, now: { relaunch })

        XCTAssertNil(try store.loadDailyLimits()?.site(for: "youtube.com")?.activeBreak)
    }

    func testSavesABreakThatEndsDuringMonitoring() async throws {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        let store = try makeStore()
        let model = makeModel(safari: FakeSafari(urls: []), store: store, now: { start })
        model.dailyDraftDomain = "youtube.com"
        model.addDailyDraftSite()
        model.setDailyLimitsActive(true)
        try model.startDailyBreak(for: "youtube.com", minutes: 5)

        await model.monitorSafari(at: start.addingTimeInterval(6 * 60))

        XCTAssertNil(try store.loadDailyLimits()?.site(for: "youtube.com")?.activeBreak)
    }

    private func makeModel(
        safari: FakeSafari,
        now: @escaping () -> Date = { Date() }
    ) throws -> FocuswardModel {
        try makeModel(safari: safari, store: makeStore(), now: now)
    }

    private func makeModel(
        safari: FakeSafari,
        store: SessionStore,
        now: @escaping () -> Date = { Date() }
    ) -> FocuswardModel {
        FocuswardModel(store: store, safari: safari, monitorsSafariAutomatically: false, now: now)
    }

    private func makeStore() throws -> SessionStore {
        try SessionStore(defaults: makeDefaults())
    }

    private func makeDefaults() throws -> UserDefaults {
        let suiteName = "FocuswardTests.\(UUID().uuidString)"
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: suiteName) }
        return try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }
}

private actor FakeSafari: SafariTabAutomation {
    struct Redirect: Sendable {
        let tabURL: String
        let destination: URL
    }

    private let openTabs: [SafariTabSnapshot]
    private(set) var redirects: [Redirect] = []
    private var onRedirect: (@MainActor @Sendable () -> Void)?

    init(urls: [String]) {
        openTabs = urls.enumerated().map { index, url in
            SafariTabSnapshot(windowIndex: 1, tabIndex: index + 1, url: url)
        }
    }

    func tabs() -> [SafariTabSnapshot] {
        openTabs
    }

    func setOnRedirect(_ action: @escaping @MainActor @Sendable () -> Void) {
        onRedirect = action
    }

    func redirect(_ tab: SafariTabSnapshot, to destination: URL) async -> Bool {
        redirects.append(Redirect(tabURL: tab.url, destination: destination))
        await onRedirect?()
        return true
    }
}
