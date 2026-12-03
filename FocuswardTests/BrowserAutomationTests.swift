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
                ),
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
                ["", "https://example.com"],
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
