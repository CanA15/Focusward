import XCTest

final class BundleResourcesTests: XCTestCase {
    func testApplicationIconIsBundled() {
        XCTAssertNotNil(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: "CFBundleIconFile") as? String, "AppIcon")
    }

    func testShieldPageUsesBundledFocuswardLogo() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "blocked", withExtension: "html"))
        let html = try String(contentsOf: url, encoding: .utf8)

        XCTAssertNotNil(Bundle.main.url(forResource: "FocuswardLogo", withExtension: "png"))
        XCTAssertTrue(
            html.contains("<img src=\"FocuswardLogo.png\" alt=\"\" class=\"logo\" width=\"256\" height=\"256\">"))
        XCTAssertTrue(html.contains("img-src 'self' file:"))
    }

    func testShieldPageExplainsDailyLimitBreaks() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "blocked", withExtension: "html"))
        let html = try String(contentsOf: url, encoding: .utf8)

        XCTAssertTrue(html.contains("Open Focusward to take a break."))
        XCTAssertTrue(html.contains("Used up today"))
        XCTAssertTrue(html.contains("You can take a break after the Block Session ends."))
    }

    func testShieldPageAvoidsInnerHTMLAndGuardsInvalidEnd() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "blocked", withExtension: "html"))
        let html = try String(contentsOf: url, encoding: .utf8)

        XCTAssertFalse(html.contains("innerHTML"))
        XCTAssertTrue(html.contains("Number.isFinite"))
    }
}
