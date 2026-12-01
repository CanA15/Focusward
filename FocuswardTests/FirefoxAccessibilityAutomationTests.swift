import XCTest
@testable import Focusward

final class FirefoxAccessibilityAutomationTests: XCTestCase {
    func testNormalizesFullAndSchemeLessWebURLs() {
        XCTAssertEqual(
            FirefoxAccessibilityAutomation.normalizeCandidateURL("https://www.youtube.com/watch?v=1"),
            "https://www.youtube.com/watch?v=1"
        )
        XCTAssertEqual(
            FirefoxAccessibilityAutomation.normalizeCandidateURL("http://example.com/path"),
            "http://example.com/path"
        )
        XCTAssertEqual(
            FirefoxAccessibilityAutomation.normalizeCandidateURL("youtube.com/watch?v=1"),
            "https://youtube.com/watch?v=1"
        )
        XCTAssertEqual(
            FirefoxAccessibilityAutomation.normalizeCandidateURL("  reddit.com  "),
            "https://reddit.com"
        )
    }

    func testRejectsSearchTermsAndNonWebAddresses() {
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL(""))
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL("how to bake bread"))
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL("localhost"))
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL("about:blank"))
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL("about:preferences"))
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL("file:///Applications/Focusward.app/Contents/Resources/blocked.html"))
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL("moz-extension://1234-5678/popup.html"))
        XCTAssertNil(FirefoxAccessibilityAutomation.normalizeCandidateURL("javascript:alert(1)"))
    }

    func testPrefersWebAreaURLOverAddressBarValue() {
        let selected = FirefoxAccessibilityAutomation.selectTabURL(
            webAreaURL: "https://www.youtube.com/watch?v=1",
            addressBarValue: "example.com",
            isAddressBarFocused: true
        )

        XCTAssertEqual(selected, "https://www.youtube.com/watch?v=1")
    }

    func testUsesUnfocusedAddressBarWhenWebAreaURLIsUnavailable() {
        let unfocused = FirefoxAccessibilityAutomation.selectTabURL(
            webAreaURL: nil,
            addressBarValue: "youtube.com/shorts/1",
            isAddressBarFocused: false
        )
        let focused = FirefoxAccessibilityAutomation.selectTabURL(
            webAreaURL: nil,
            addressBarValue: "youtube.com",
            isAddressBarFocused: true
        )

        XCTAssertEqual(unfocused, "https://youtube.com/shorts/1")
        XCTAssertNil(focused)
    }

    func testRanksFirefoxAddressBarCandidatesAboveOtherToolbarInputs() {
        let exactInput = FirefoxAccessibilityAutomation.addressBarPriority(
            role: "AXTextField",
            domIdentifier: "urlbar-input",
            isInsideToolbar: true,
            isValueSettable: true,
            value: "youtube.com"
        )
        let toolbarURLField = FirefoxAccessibilityAutomation.addressBarPriority(
            role: "AXTextField",
            domIdentifier: nil,
            isInsideToolbar: true,
            isValueSettable: true,
            value: "youtube.com"
        )
        let toolbarSearchField = FirefoxAccessibilityAutomation.addressBarPriority(
            role: "AXTextField",
            domIdentifier: nil,
            isInsideToolbar: true,
            isValueSettable: true,
            value: "search query"
        )
        let pageField = FirefoxAccessibilityAutomation.addressBarPriority(
            role: "AXTextField",
            domIdentifier: nil,
            isInsideToolbar: false,
            isValueSettable: true,
            value: "youtube.com"
        )
        let readOnlyField = FirefoxAccessibilityAutomation.addressBarPriority(
            role: "AXTextField",
            domIdentifier: nil,
            isInsideToolbar: true,
            isValueSettable: false,
            value: "youtube.com"
        )

        XCTAssertGreaterThan(exactInput, toolbarURLField)
        XCTAssertGreaterThan(toolbarURLField, toolbarSearchField)
        XCTAssertGreaterThan(toolbarSearchField, 0)
        XCTAssertEqual(pageField, 0)
        XCTAssertEqual(readOnlyField, 0)
    }
}
