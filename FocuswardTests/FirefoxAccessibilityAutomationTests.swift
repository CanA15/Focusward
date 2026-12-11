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
        XCTAssertNil(
            FirefoxAccessibilityAutomation.normalizeCandidateURL(
                "file:///Applications/Focusward.app/Contents/Resources/blocked.html"))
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

    func testRanksFirefoxAddressBarCandidatesAndRejectsSearchFields() {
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
        let explicitSearchBarWithURL = FirefoxAccessibilityAutomation.addressBarPriority(
            role: "AXTextField",
            domIdentifier: "searchbar-textbox",
            isInsideToolbar: true,
            isValueSettable: true,
            value: "youtube.com"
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
        XCTAssertGreaterThan(toolbarURLField, 0)
        XCTAssertEqual(toolbarSearchField, 0)
        XCTAssertEqual(explicitSearchBarWithURL, 0)
        XCTAssertEqual(pageField, 0)
        XCTAssertEqual(readOnlyField, 0)
    }

    func testValidatesFallbackAddressBarHostAgainstWebAreaURL() {
        XCTAssertTrue(
            FirefoxAccessibilityAutomation.canUseAddressBarCandidate(
                priority: 100,
                candidateValue: "other.example",
                webAreaURL: "https://youtube.com/watch?v=1"
            )
        )
        XCTAssertTrue(
            FirefoxAccessibilityAutomation.canUseAddressBarCandidate(
                priority: 70,
                candidateValue: "youtube.com/watch?v=1",
                webAreaURL: "https://www.youtube.com/watch?v=1"
            )
        )
        XCTAssertFalse(
            FirefoxAccessibilityAutomation.canUseAddressBarCandidate(
                priority: 70,
                candidateValue: "example.com",
                webAreaURL: "https://youtube.com/watch?v=1"
            )
        )
        XCTAssertTrue(
            FirefoxAccessibilityAutomation.canUseAddressBarCandidate(
                priority: 70,
                candidateValue: "youtube.com",
                webAreaURL: nil
            )
        )
    }

    func testRequiresFocusOrConfirmSupportBeforePreparingRedirect() {
        XCTAssertTrue(FirefoxAccessibilityAutomation.canPrepareRedirect(focusSucceeded: true, supportsConfirm: false))
        XCTAssertTrue(FirefoxAccessibilityAutomation.canPrepareRedirect(focusSucceeded: false, supportsConfirm: true))
        XCTAssertTrue(FirefoxAccessibilityAutomation.canPrepareRedirect(focusSucceeded: true, supportsConfirm: true))
        XCTAssertFalse(FirefoxAccessibilityAutomation.canPrepareRedirect(focusSucceeded: false, supportsConfirm: false))
    }

    func testRequiresMainWindowFocusedAddressBarAndExpectedValueBeforeReturn() {
        let shield = "file:///Applications/Focusward.app/Contents/Resources/blocked.html#host=youtube.com"
        XCTAssertTrue(
            FirefoxAccessibilityAutomation.canSubmitWithReturnKey(
                isWindowMain: true,
                isAddressBarFocused: true,
                addressBarValue: shield,
                expectedDestination: shield
            )
        )
        XCTAssertFalse(
            FirefoxAccessibilityAutomation.canSubmitWithReturnKey(
                isWindowMain: false,
                isAddressBarFocused: true,
                addressBarValue: shield,
                expectedDestination: shield
            )
        )
        XCTAssertFalse(
            FirefoxAccessibilityAutomation.canSubmitWithReturnKey(
                isWindowMain: true,
                isAddressBarFocused: false,
                addressBarValue: shield,
                expectedDestination: shield
            )
        )
        XCTAssertFalse(
            FirefoxAccessibilityAutomation.canSubmitWithReturnKey(
                isWindowMain: true,
                isAddressBarFocused: true,
                addressBarValue: "https://youtube.com",
                expectedDestination: shield
            )
        )
    }
}
