import AppKit
import SwiftUI
import WebKit
import XCTest

@testable import Focusward

@MainActor
final class AppEndToEndTests: XCTestCase {
    // MARK: - Real Mouse & Control Interactions

    func testHoldButtonWorksStandaloneAndInsideStillnessGroup() async throws {
        var completed = 0
        let standalone = StillnessHoldButton(idleTitle: "Hold to confirm", duration: 0.15) {
            completed += 1
        }
        .padding(20)

        let window = hostInWindow(standalone, size: NSSize(width: 260, height: 100))
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(80))

        let overlay = try findHoldOverlay(in: window)
        let center = centerInWindow(of: overlay)
        XCTAssertTrue(window.contentView?.hitTest(center) === overlay)

        // Short release and drag-outside must not complete.
        sendMouse(.leftMouseDown, at: center, in: window)
        try await Task.sleep(for: .milliseconds(40))
        sendMouse(.leftMouseUp, at: center, in: window)
        XCTAssertEqual(completed, 0)

        sendMouse(.leftMouseDown, at: center, in: window)
        try await Task.sleep(for: .milliseconds(40))
        sendMouse(.leftMouseDragged, at: NSPoint(x: center.x + 120, y: center.y + 120), in: window)
        try await Task.sleep(for: .milliseconds(200))
        sendMouse(.leftMouseUp, at: NSPoint(x: center.x + 120, y: center.y + 120), in: window)
        XCTAssertEqual(completed, 0)

        // Continuous hold completes standalone and inside StillnessGroup.
        sendMouse(.leftMouseDown, at: center, in: window)
        try await Task.sleep(for: .milliseconds(240))
        sendMouse(.leftMouseUp, at: center, in: window)
        XCTAssertEqual(completed, 1)

        var groupCompleted = 0
        let grouped = StillnessGroup {
            StillnessHoldButton(idleTitle: "Hold inside group", duration: 0.15) { groupCompleted += 1 }
                .padding(20)
        }
        .padding(20)

        let groupWindow = hostInWindow(grouped, size: NSSize(width: 300, height: 140))
        defer { groupWindow.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(80))

        let groupOverlay = try findHoldOverlay(in: groupWindow)
        let groupPt = centerInWindow(of: groupOverlay)
        XCTAssertTrue(groupWindow.contentView?.hitTest(groupPt) === groupOverlay)
        sendMouse(.leftMouseDown, at: groupPt, in: groupWindow)
        try await Task.sleep(for: .milliseconds(240))
        sendMouse(.leftMouseUp, at: groupPt, in: groupWindow)
        XCTAssertEqual(groupCompleted, 1)
    }

    func testSegmentedControlAndStillnessButtonRespondToRealClicks() async throws {
        let segBox = SegmentedBox()
        let segWindow = hostInWindow(SegmentedHost(box: segBox), size: NSSize(width: 320, height: 100))
        defer { segWindow.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(80))

        let segBounds = try XCTUnwrap(segWindow.contentView?.bounds)
        click(at: NSPoint(x: segBounds.width * 0.80, y: segBounds.midY), in: segWindow)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(segBox.selection, .thirtyDays)

        click(at: NSPoint(x: segBounds.width * 0.20, y: segBounds.midY), in: segWindow)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(segBox.selection, .today)

        let clicks = CounterBox()
        let btnWindow = hostInWindow(
            StillnessGroup {
                StillnessButton(title: "Start 45m", icon: "play.fill", kind: .primary, size: .large) {
                    clicks.count += 1
                }
                .padding(20)
            }
            .padding(20),
            size: NSSize(width: 260, height: 140)
        )
        defer { btnWindow.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(80))

        let btnBounds = try XCTUnwrap(btnWindow.contentView?.bounds)
        click(at: NSPoint(x: btnBounds.midX, y: btnBounds.midY), in: btnWindow)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(clicks.count, 1)
    }

    func testRealSwitchesAndHoldConfirmationAcrossSessionDailyAndMenuBarViews() async throws {
        let model = try makeModel(defaults: makeDefaults(), browsers: StubE2EBrowsers(), clock: TestClock(Date()))
        model.addSessionSite("reddit.com")
        model.addDailySite("youtube.com", allowanceMinutes: 30)

        // Block Session: real NSSwitch inside StillnessGroup toggles blocking, active session shows HoldPressNSView.
        let sessionWindow = hostInWindow(FocusSessionView().environment(model), size: NSSize(width: 808, height: 740))
        defer { sessionWindow.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(100))

        let siteSwitch = try XCTUnwrap(findSwitches(in: sessionWindow).first)
        XCTAssertTrue(sessionWindow.contentView?.hitTest(centerInWindow(of: siteSwitch)) === siteSwitch)
        siteSwitch.performClick(nil)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertTrue(model.domains.isEmpty)

        siteSwitch.performClick(nil)
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(model.domains, ["reddit.com"])

        model.startSession()
        try await Task.sleep(for: .milliseconds(280))
        let sessionHold = try findHoldOverlay(in: sessionWindow)
        XCTAssertTrue(sessionWindow.contentView?.hitTest(centerInWindow(of: sessionHold)) === sessionHold)
        model.endSessionEarly()

        // Daily Limits: real master NSSwitch activates limits; MenuBar switch-off reveals inline HoldPressNSView.
        let dailyWindow = hostInWindow(DailyLimitsView().environment(model), size: NSSize(width: 808, height: 740))
        defer { dailyWindow.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(100))

        let dailySwitches = findSwitches(in: dailyWindow)
        XCTAssertEqual(dailySwitches.count, 2)
        let masterSwitch = try XCTUnwrap(dailySwitches.max { centerInWindow(of: $0).y < centerInWindow(of: $1).y })
        masterSwitch.performClick(nil)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(model.dailyLimits.isActive)

        let popover = hostInWindow(
            MenuBarContentView(showMainWindow: {}).environment(model),
            size: NSSize(width: 300, height: 390)
        )
        defer { popover.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(100))

        let popoverSwitch = try XCTUnwrap(findSwitches(in: popover).first)
        popoverSwitch.performClick(nil)
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertTrue(model.dailyLimits.isActive, "Turning limits off requires completing the hold")
        let inlineHold = try findHoldOverlay(in: popover)
        XCTAssertTrue(popover.contentView?.hitTest(centerInWindow(of: inlineHold)) === inlineHold)
    }

    func testStatisticsTimeframesClockToggleAndShowAllRowRespondToRealClicks() async throws {
        let clock = TestClock(try gmtDate(2026, 12, 10, 14, 30))
        let browsers = StubE2EBrowsers()
        let model = try makeModel(defaults: makeDefaults(), browsers: browsers, clock: clock)
        for index in 1...8 {
            let site = "site\(index).com"
            model.addSessionSite(site)
            await browsers.setFrontURL("https://\(site)/")
            await model.monitorBrowsers(at: clock.date)
            clock.date = clock.date.addingTimeInterval(5)
            await model.monitorBrowsers(at: clock.date)
        }
        await browsers.setFrontURL(nil)

        let window = hostInWindow(
            SectionHostView(model: model, initialSection: .statistics),
            size: NSSize(width: 1020, height: 840)
        )
        defer { window.orderOut(nil) }
        try await Task.sleep(for: .milliseconds(120))

        // Click "Today", then click "24h" in the hourly chart header via accessibility frames.
        try clickAccessibilityButton(titled: "Today", in: window)
        try await Task.sleep(for: .milliseconds(120))
        try clickAccessibilityButton(titled: "24h", in: window)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(model.statisticsClockFormat, .twentyFourHour)

        // Click "7 Days" back and click "Show all 8 websites" inside the clipped website table.
        try clickAccessibilityButton(titled: "7 Days", in: window)
        try await Task.sleep(for: .milliseconds(120))
        let collapsedHeight = scrollDocumentHeight(in: window)
        try clickAccessibilityButton(titled: "Show all 8 websites", in: window)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertGreaterThan(scrollDocumentHeight(in: window), collapsedHeight)
    }

    // MARK: - Blocking -> Live WKWebView blocked.html -> Break -> Relaunch E2E

    func testSessionBlockingGeneratesWorkingBlockedPageInWebKit() async throws {
        let clock = TestClock(Date())
        let browsers = StubE2EBrowsers()
        let model = makeModel(defaults: try makeDefaults(), browsers: browsers, clock: clock)
        model.addSessionSite("youtube.com")
        model.selectDuration(.preset(45))
        model.startSession()

        await browsers.setTabs([
            BrowserTabSnapshot(
                browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: 1),
                url: "https://m.youtube.com/watch?v=abc"),
            BrowserTabSnapshot(
                browser: .chrome, target: .windowTab(windowIndex: 1, tabIndex: 1),
                url: "https://developer.apple.com/documentation"),
        ])
        await model.monitorBrowsers(at: clock.date)

        let redirects = await browsers.takeRedirects()
        XCTAssertEqual(redirects.count, 1)
        let dom = try await loadBlockedPageDOM(from: redirects[0].destination)
        XCTAssertEqual(dom["host"], "m.youtube.com")
        XCTAssertEqual(dom["status"], "Blocking")
        XCTAssertTrue(dom["ends"]?.hasPrefix("Until ") == true)
        XCTAssertNotEqual(dom["timer"], "--:--")
    }

    func testDailyLimitsBreakLiveBlockedPageAndRelaunchEndToEnd() async throws {
        // Fixed noon GMT clock avoids crossing UTC midnight during the break/relaunch sequence.
        let clock = TestClock(try gmtDate(2026, 12, 10, 12, 0))
        let defaults = try makeDefaults()
        let browsers = StubE2EBrowsers()
        let model = makeModel(defaults: defaults, browsers: browsers, clock: clock)
        model.addDailySite("reddit.com", allowanceMinutes: 90)
        model.addDailySite("instagram.com", allowanceMinutes: 0)
        model.setDailyLimitsActive(true)

        await browsers.setTabs([
            BrowserTabSnapshot(
                browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: 1),
                url: "https://old.reddit.com/r/swift"),
            BrowserTabSnapshot(
                browser: .firefox, target: .firefoxWindow(processID: 42, windowIndex: 1),
                url: "https://www.instagram.com/explore/"),
        ])
        await model.monitorBrowsers(at: clock.date)

        let redirects = await browsers.takeRedirects()
        XCTAssertEqual(redirects.count, 2)
        let dailyDOM = try await loadBlockedPageDOM(from: redirects[0].destination)
        XCTAssertEqual(dailyDOM["status"], "Limits on")
        XCTAssertEqual(dailyDOM["timer"], "1h 30m")
        XCTAssertTrue(try XCTUnwrap(redirects[1].destination.fragment).contains("left=0"))

        // Active break allows browsing & counts screen time; expiry re-blocks; relaunch restores state.
        try model.startDailyBreak(for: "reddit.com", minutes: 5)
        await browsers.setTabs([
            BrowserTabSnapshot(
                browser: .safari, target: .windowTab(windowIndex: 1, tabIndex: 1),
                url: "https://old.reddit.com/r/swift")
        ])
        await browsers.setFrontURL("https://old.reddit.com/r/swift")
        for _ in 0..<6 {
            await model.monitorBrowsers(at: clock.date)
            clock.date = clock.date.addingTimeInterval(5)
        }
        let duringBreak = await browsers.takeRedirects()
        XCTAssertTrue(duringBreak.isEmpty)

        clock.date = clock.date.addingTimeInterval(300)
        await model.monitorBrowsers(at: clock.date)
        let afterBreak = await browsers.takeRedirects()
        XCTAssertEqual(afterBreak.count, 1)

        model.stopCountingWebsiteTime()
        let relaunched = makeModel(defaults: defaults, browsers: browsers, clock: clock)
        XCTAssertTrue(relaunched.dailyLimits.isActive)
        let summary = relaunched.statisticsSummary(for: .today, at: clock.date)
        XCTAssertEqual(summary.websites.first?.domain, "reddit.com")
        XCTAssertGreaterThanOrEqual(summary.websites.first?.seconds ?? 0, 25)
        XCTAssertGreaterThanOrEqual(summary.totalBlockedAttempts, 3)
    }

    func testBlockedPageHandlesUsedUpMidnightResetAndHugeEndTimestamp() async throws {
        let futureEnd = Int(Date().timeIntervalSince1970) + 3_600
        let usedUpDOM = try await loadBlockedPageDOM(
            from: try blockedPageURL(fragment: "end=\(futureEnd)&host=www.instagram.com&mode=daily&left=0")
        )
        XCTAssertEqual(usedUpDOM["status"], "Used up today")
        XCTAssertEqual(usedUpDOM["usedUp"], "true")

        let pastEnd = Int(Date().timeIntervalSince1970) - 10
        let resetDOM = try await loadBlockedPageDOM(
            from: try blockedPageURL(fragment: "end=\(pastEnd)&host=www.instagram.com&mode=daily&left=0")
        )
        XCTAssertEqual(resetDOM["status"], "Allowance reset")
        XCTAssertEqual(resetDOM["finished"], "true")
        XCTAssertEqual(resetDOM["usedUp"], "false")

        let hugeEndDOM = try await loadBlockedPageDOM(
            from: try blockedPageURL(fragment: "end=9999999999999999&host=youtube.com&mode=session")
        )
        XCTAssertEqual(hugeEndDOM["timer"], "--:--")
        XCTAssertFalse(hugeEndDOM["ends"]?.contains("Invalid Date") == true)
    }

    func testSharedModelStaysSafeAndDoesNotAutoMonitorUnderTests() {
        XCTAssertTrue(AppRuntime.isRunningTestsOrPreviews)
        XCTAssertFalse(FocuswardModel.shared.monitorsBrowsersAutomatically)
    }

    func testSystemScriptingDictionaryAndUsageProbeSanity() throws {
        _ = UsageProbe.system.isUserActive()
        _ = UsageProbe.system.frontmostBrowser()

        let safariCandidates = [
            URL(fileURLWithPath: "/Applications/Safari.app"),
            URL(fileURLWithPath: "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"),
        ]
        if let safariURL = safariCandidates.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            let schema = try XCTUnwrap(ScriptingDictionary.load(from: safariURL))
            XCTAssertNotNil(schema.activeTabProperty)
            XCTAssertTrue(schema.hasDirectWindowTabs)
        }
    }
}

// MARK: - Helpers

extension AppEndToEndTests {
    private func makeModel(
        defaults: UserDefaults,
        browsers: StubE2EBrowsers,
        clock: TestClock
    ) -> FocuswardModel {
        FocuswardModel(
            store: SessionStore(defaults: defaults),
            browserAutomation: browsers,
            usage: UsageProbe(frontmostBrowser: { .safari }, isUserActive: { true }),
            monitorsBrowsersAutomatically: false,
            now: { clock.date },
            calendar: gmtCalendar
        )
    }

    private func hostInWindow<V: View>(_ view: V, size: NSSize) -> NSWindow {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.contentView = hosting
        window.makeKeyAndOrderFront(nil)
        if NSApp.responds(to: Selector(("setAccessibilityEnhancedUserInterface:"))) {
            NSApp.setValue(true, forKey: "accessibilityEnhancedUserInterface")
        }
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        return window
    }

    private func loadBlockedPageDOM(from url: URL) async throws -> [String: String] {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 680))
        let waiter = BlockedPageWaiter()
        webView.navigationDelegate = waiter
        try await waiter.load(url, in: webView)
        let script = """
            ({
                host: document.getElementById('host').textContent,
                status: document.getElementById('status').textContent,
                timer: document.getElementById('timer').textContent,
                ends: document.getElementById('ends').textContent,
                usedUp: String(document.getElementById('card').classList.contains('used-up')),
                finished: String(document.getElementById('card').classList.contains('finished'))
            })
            """
        let raw = try await webView.evaluateJavaScript(script)
        return raw as? [String: String] ?? [:]
    }

    private func blockedPageURL(fragment: String) throws -> URL {
        let resource = try XCTUnwrap(Bundle.main.url(forResource: "blocked", withExtension: "html"))
        var components = try XCTUnwrap(URLComponents(url: resource, resolvingAgainstBaseURL: false))
        components.percentEncodedFragment = fragment
        return try XCTUnwrap(components.url)
    }

    private func clickAccessibilityButton(titled title: String, in window: NSWindow) throws {
        window.layoutIfNeeded()
        window.contentView?.layoutSubtreeIfNeeded()
        var visited: Set<ObjectIdentifier> = []
        let nodes = accessibilityNodes(in: window.contentView ?? window, visited: &visited)
        let match = nodes.first { node in
            let role = axObject(node, selector: #selector(NSAccessibilityProtocol.accessibilityRole)) as? String
            guard
                role == NSAccessibility.Role.button.rawValue
                    || role == NSAccessibility.Role.radioButton.rawValue
            else {
                return false
            }
            guard let frame = axFrame(of: node), !frame.isEmpty else { return false }
            return axTexts(of: node).contains(title)
        }
        let node = try XCTUnwrap(match, "Missing accessibility button '\(title)'")
        let screenFrame = try XCTUnwrap(axFrame(of: node))
        let windowPoint = window.convertPoint(fromScreen: NSPoint(x: screenFrame.midX, y: screenFrame.midY))
        click(at: windowPoint, in: window)
    }

    private func axObject(_ node: any NSObjectProtocol, selector: Selector) -> Any? {
        guard node.responds(to: selector) else { return nil }
        return node.perform(selector)?.takeUnretainedValue()
    }

    private func axFrame(of node: any NSObjectProtocol) -> NSRect? {
        (node as? any NSAccessibilityElementProtocol)?.accessibilityFrame()
    }

    private func axChildren(of node: any NSObjectProtocol) -> [any NSObjectProtocol] {
        (axObject(node, selector: #selector(NSAccessibilityProtocol.accessibilityChildren)) as? [Any])?
            .compactMap { $0 as? any NSObjectProtocol } ?? []
    }

    private func axTexts(of node: any NSObjectProtocol) -> [String] {
        func directTexts(_ item: any NSObjectProtocol) -> [String] {
            [
                axObject(item, selector: #selector(NSAccessibilityProtocol.accessibilityTitle)) as? String,
                axObject(item, selector: #selector(NSAccessibilityProtocol.accessibilityLabel)) as? String,
                axObject(item, selector: #selector(NSAccessibilityProtocol.accessibilityValue)) as? String,
            ].compactMap { $0 }
        }
        var texts = directTexts(node)
        for child in axChildren(of: node) {
            texts.append(contentsOf: directTexts(child))
        }
        return texts
    }

    private func accessibilityNodes(
        in root: any NSObjectProtocol,
        visited: inout Set<ObjectIdentifier>
    ) -> [any NSObjectProtocol] {
        guard visited.insert(ObjectIdentifier(root)).inserted else { return [] }
        var result: [any NSObjectProtocol] = [root]
        var children = axChildren(of: root)
        if let view = root as? NSView {
            children.append(contentsOf: view.subviews)
        }
        for child in children {
            result.append(contentsOf: accessibilityNodes(in: child, visited: &visited))
        }
        return result
    }

    private func findHoldOverlay(in window: NSWindow) throws -> NSView {
        try XCTUnwrap(
            findViews(in: window.contentView) {
                String(describing: type(of: $0)).contains("HoldPressNSView")
            }.first)
    }

    private func findSwitches(in window: NSWindow) -> [NSSwitch] {
        findViews(in: window.contentView) { $0 is NSSwitch }.compactMap { $0 as? NSSwitch }
    }

    private func scrollDocumentHeight(in window: NSWindow) -> CGFloat {
        findViews(in: window.contentView) { $0 is NSScrollView }
            .compactMap { ($0 as? NSScrollView)?.documentView?.frame.height }
            .max() ?? 0
    }

    private func findViews(in root: NSView?, matching predicate: (NSView) -> Bool) -> [NSView] {
        guard let root else { return [] }
        var found: [NSView] = predicate(root) ? [root] : []
        for child in root.subviews { found.append(contentsOf: findViews(in: child, matching: predicate)) }
        return found
    }

    private func centerInWindow(of view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    private func click(at point: NSPoint, in window: NSWindow) {
        sendMouse(.leftMouseDown, at: point, in: window)
        sendMouse(.leftMouseUp, at: point, in: window)
    }

    private func sendMouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow) {
        guard
            let event = NSEvent.mouseEvent(
                with: type,
                location: point,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber,
                context: nil,
                eventNumber: 0,
                clickCount: 1,
                pressure: type == .leftMouseDown || type == .leftMouseDragged ? 1 : 0
            )
        else {
            XCTFail("Couldn't synthesize mouse event")
            return
        }
        window.sendEvent(event)
    }
}

@MainActor private final class SegmentedBox { var selection: StatisticsTimeframe = .sevenDays }
@MainActor private final class CounterBox { var count = 0 }

private struct SegmentedHost: View {
    let box: SegmentedBox
    @State private var selection: StatisticsTimeframe = .sevenDays

    var body: some View {
        StillnessSegmentedControl(
            options: StatisticsTimeframe.allCases,
            selection: selection,
            label: \.rawValue,
            accessibilityLabel: "Timeframe"
        ) { next in
            selection = next
            box.selection = next
        }
        .padding(20)
    }
}

private struct SectionHostView: View {
    let model: FocuswardModel
    @State var selectedSection: FocuswardSection?

    init(model: FocuswardModel, initialSection: FocuswardSection) {
        self.model = model
        _selectedSection = State(initialValue: initialSection)
    }

    var body: some View {
        ContentView(selectedSection: $selectedSection).environment(model)
    }
}

private actor StubE2EBrowsers: BrowserTabAutomation {
    struct RedirectRecord: Sendable {
        let tab: BrowserTabSnapshot
        let destination: URL
    }

    private var tabs: [BrowserTabSnapshot] = []
    private var frontURL: String?
    private var redirects: [RedirectRecord] = []

    func setTabs(_ next: [BrowserTabSnapshot]) { tabs = next }
    func setFrontURL(_ url: String?) { frontURL = url }

    func takeRedirects() -> [RedirectRecord] {
        let result = redirects
        redirects.removeAll()
        return result
    }

    func scan() -> BrowserScanResult { BrowserScanResult(tabs: tabs, errors: []) }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool {
        redirects.append(RedirectRecord(tab: tab, destination: destination))
        return true
    }

    func frontTabURL(of browser: SupportedBrowser) -> String? { browser == .safari ? frontURL : nil }
}

@MainActor
private final class BlockedPageWaiter: NSObject, WKNavigationDelegate {
    private var continuation: CheckedContinuation<Void, Error>?

    func load(_ url: URL, in webView: WKWebView) async throws {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        try await Task.sleep(for: .milliseconds(80))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation?) {
        continuation?.resume()
        continuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation?, withError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation?,
        withError error: Error
    ) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}
