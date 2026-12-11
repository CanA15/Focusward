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

    func testValidatesFallbackDefinitionPathAndSize() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("FocuswardSdefTests-\(UUID().uuidString)", isDirectory: true)
        let resources = tempRoot.appendingPathComponent("Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: resources, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempRoot) }

        let validFile = resources.appendingPathComponent("Browser.sdef")
        try Data("<dictionary/>".utf8).write(to: validFile)

        let outsideFile = tempRoot.appendingPathComponent("Outside.sdef")
        try Data("<dictionary/>".utf8).write(to: outsideFile)

        let symlinkFile = resources.appendingPathComponent("Link.sdef")
        try FileManager.default.createSymbolicLink(at: symlinkFile, withDestinationURL: outsideFile)

        let oversizedFile = resources.appendingPathComponent("Huge.sdef")
        try Data(count: ScriptingDictionary.maxDefinitionBytes + 1).write(to: oversizedFile)

        XCTAssertEqual(
            ScriptingDictionary.fallbackDefinitionURL(in: resources, named: "Browser.sdef"),
            validFile.resolvingSymlinksInPath().standardizedFileURL
        )
        XCTAssertNil(ScriptingDictionary.fallbackDefinitionURL(in: resources, named: ""))
        XCTAssertNil(ScriptingDictionary.fallbackDefinitionURL(in: resources, named: "../Outside.sdef"))
        XCTAssertNil(ScriptingDictionary.fallbackDefinitionURL(in: resources, named: "/etc/hosts"))
        XCTAssertNil(ScriptingDictionary.fallbackDefinitionURL(in: resources, named: "Link.sdef"))
        XCTAssertNil(ScriptingDictionary.fallbackDefinitionURL(in: resources, named: "Huge.sdef"))
        XCTAssertEqual(ScriptingDictionary.readBoundedDefinition(at: validFile), Data("<dictionary/>".utf8))
        XCTAssertNil(ScriptingDictionary.readBoundedDefinition(at: oversizedFile))
    }

    func testRejectsOversizedDataAndDoesNotResolveExternalEntities() throws {
        XCTAssertNil(ScriptingDictionary.parse(Data(count: ScriptingDictionary.maxDefinitionBytes + 1)))

        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("FocuswardXXE-\(UUID().uuidString).txt")
        try Data("pURL".utf8).write(to: tempFile)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempFile) }

        let xxeXML = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE dictionary [
              <!ENTITY urlCode SYSTEM "\(tempFile.absoluteString)">
            ]>
            <dictionary>
              <suite name="Test" code="test">
                <class name="window" code="cwin"><element type="tab"/></class>
                <class name="tab" code="bTab"><property name="URL" code="&urlCode;" type="text"/></class>
              </suite>
            </dictionary>
            """
        XCTAssertNil(ScriptingDictionary.parse(Data(xxeXML.utf8)))
    }
}
