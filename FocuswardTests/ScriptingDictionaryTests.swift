import Carbon
import XCTest
@testable import Focusward

final class ScriptingDictionaryTests: XCTestCase {
    func testParsesSafariScriptingDefinition() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <dictionary>
          <suite name="Safari suite" code="sfri">
            <class-extension extends="window">
              <property type="tab" name="current tab" code="cTab"/>
              <element type="tab"/>
            </class-extension>
            <class-extension extends="document">
              <property type="text" name="URL" code="docU"/>
            </class-extension>
            <class name="tab" code="bTab">
              <property type="text" name="URL" code="pURL"/>
            </class>
          </suite>
        </dictionary>
        """

        let schema = try XCTUnwrap(ScriptingDictionary.parse(Data(xml.utf8)))

        XCTAssertEqual(schema, BrowserScriptingSchema.safari)
    }

    func testParsesChromeScriptingDefinition() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <dictionary>
          <suite name="Standard Suite" code="core">
            <class name="window" code="cwin">
              <element type="tab"/>
              <property name="active tab" code="acTa" type="tab"/>
            </class>
          </suite>
          <suite name="Chromium Suite" code="CrSu">
            <class name="tab" code="CrTb">
              <property name="URL" code="URL " type="text"/>
            </class>
            <class name="bookmark item" code="CrBI">
              <property name="URL" code="bmUR" type="text"/>
            </class>
          </suite>
        </dictionary>
        """

        let schema = try XCTUnwrap(ScriptingDictionary.parse(Data(xml.utf8)))

        XCTAssertEqual(schema, BrowserScriptingSchema.chrome)
    }

    func testParsesArcSpaceHierarchyScriptingDefinition() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <dictionary>
          <suite name="Arc Suite" code="arcS">
            <class name="window" code="cwin">
              <element type="space"/>
              <property name="active tab" code="aTab" type="tab"/>
            </class>
            <class name="space" code="aSpc">
              <element type="tab"/>
            </class>
            <class name="tab" code="tb  ">
              <property name="URL" code="PURL" type="text"/>
            </class>
          </suite>
        </dictionary>
        """

        let schema = try XCTUnwrap(ScriptingDictionary.parse(Data(xml.utf8)))

        XCTAssertEqual(schema.windowClass, DescType(cWindow))
        XCTAssertEqual(schema.tabContainer, .space(spaceClass: try XCTUnwrap(ScriptingDictionary.fourCharCode("aSpc"))))
        XCTAssertEqual(schema.tabClass, try XCTUnwrap(ScriptingDictionary.fourCharCode("tb  ")))
        XCTAssertEqual(schema.urlProperty, try XCTUnwrap(ScriptingDictionary.fourCharCode("PURL")))
        XCTAssertEqual(schema.activeTabProperty, try XCTUnwrap(ScriptingDictionary.fourCharCode("aTab")))
        XCTAssertFalse(schema.hasDirectWindowTabs)
    }

    func testParsesActiveTabOnlyScriptingDefinition() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <dictionary>
          <suite name="Custom Suite" code="cust">
            <class name="window" code="cwin">
              <property name="active tab" code="acTa" type="tab"/>
            </class>
            <class name="tab" code="cTab">
              <property name="url" code="pURL" type="text"/>
            </class>
          </suite>
        </dictionary>
        """

        let schema = try XCTUnwrap(ScriptingDictionary.parse(Data(xml.utf8)))

        XCTAssertEqual(schema.tabContainer, .window)
        XCTAssertFalse(schema.hasDirectWindowTabs)
        XCTAssertEqual(schema.activeTabProperty, try XCTUnwrap(ScriptingDictionary.fourCharCode("acTa")))
    }

    func testRejectsIncompleteOrMalformedScriptingDefinitions() {
        XCTAssertNil(ScriptingDictionary.fourCharCode("abc"))
        XCTAssertNil(ScriptingDictionary.fourCharCode("abcde"))
        XCTAssertNil(ScriptingDictionary.parse(Data("not xml".utf8)))

        let missingTabURL = """
        <?xml version="1.0" encoding="UTF-8"?>
        <dictionary>
          <suite name="Broken" code="brkn">
            <class name="window" code="cwin">
              <element type="tab"/>
            </class>
            <class name="tab" code="CrTb"/>
          </suite>
        </dictionary>
        """
        XCTAssertNil(ScriptingDictionary.parse(Data(missingTabURL.utf8)))
    }

    func testLoadsInstalledSafariAndChromeDictionaries() {
        let safariURL = URL(fileURLWithPath: "/Applications/Safari.app")
        if FileManager.default.fileExists(atPath: safariURL.path) {
            XCTAssertEqual(ScriptingDictionary.load(from: safariURL), BrowserScriptingSchema.safari)
        }

        let chromeURL = URL(fileURLWithPath: "/Applications/Google Chrome.app")
        if FileManager.default.fileExists(atPath: chromeURL.path) {
            XCTAssertEqual(ScriptingDictionary.load(from: chromeURL), BrowserScriptingSchema.chrome)
        }
    }
}
