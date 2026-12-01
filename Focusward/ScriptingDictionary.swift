import Carbon
import Foundation

struct BrowserScriptingSchema: Equatable, Sendable {
    enum TabContainer: Equatable, Sendable {
        case window
        case space(spaceClass: DescType)
    }

    let windowClass: DescType
    let tabContainer: TabContainer
    let tabClass: DescType
    let urlProperty: DescType
    let activeTabProperty: DescType?
    let hasDirectWindowTabs: Bool

    static let safari = BrowserScriptingSchema(
        windowClass: DescType(cWindow),
        tabContainer: .window,
        tabClass: 0x6254_6162, // 'bTab'
        urlProperty: 0x7055_524C, // 'pURL'
        activeTabProperty: 0x6354_6162, // 'cTab'
        hasDirectWindowTabs: true
    )

    static let chrome = BrowserScriptingSchema(
        windowClass: DescType(cWindow),
        tabContainer: .window,
        tabClass: 0x4372_5462, // 'CrTb'
        urlProperty: 0x5552_4C20, // 'URL '
        activeTabProperty: 0x6163_5461, // 'acTa'
        hasDirectWindowTabs: true
    )
}

enum ScriptingDictionary {
    static func load(from applicationURL: URL) -> BrowserScriptingSchema? {
        var unmanagedData: Unmanaged<CFData>?
        let status = OSACopyScriptingDefinitionFromURL(applicationURL as CFURL, 0, &unmanagedData)
        if status == noErr, let data = unmanagedData?.takeRetainedValue() as Data?, let schema = parse(data) {
            return schema
        }

        // Fall back to reading the bundled .sdef file directly if OSA cannot open it.
        guard
            let bundle = Bundle(url: applicationURL),
            let definitionName = bundle.object(forInfoDictionaryKey: "OSAScriptingDefinition") as? String,
            let resourceURL = bundle.resourceURL?.appendingPathComponent(definitionName),
            let data = try? Data(contentsOf: resourceURL)
        else {
            return nil
        }
        return parse(data)
    }

    static func parse(_ data: Data) -> BrowserScriptingSchema? {
        let delegate = ParserDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse() else { return nil }
        return delegate.schema()
    }

    static func fourCharCode(_ value: String) -> DescType? {
        let bytes = Array(value.utf8)
        guard bytes.count == 4 else { return nil }
        return (DescType(bytes[0]) << 24)
            | (DescType(bytes[1]) << 16)
            | (DescType(bytes[2]) << 8)
            | DescType(bytes[3])
    }

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        private var classStack: [String] = []
        private var classCodes: [String: DescType] = [:]
        private var classElements: [String: Set<String>] = [:]
        private var classProperties: [String: [String: DescType]] = [:]

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String]
        ) {
            switch elementName {
            case "class":
                guard let name = attributeDict["name"]?.lowercased() else { return }
                classStack.append(name)
                if let codeString = attributeDict["code"], let code = ScriptingDictionary.fourCharCode(codeString) {
                    classCodes[name] = code
                }
            case "class-extension":
                guard let target = attributeDict["extends"]?.lowercased() else { return }
                classStack.append(target)
            case "element":
                guard let currentClass = classStack.last, let type = attributeDict["type"]?.lowercased() else { return }
                classElements[currentClass, default: []].insert(type)
            case "property":
                guard
                    let currentClass = classStack.last,
                    let name = attributeDict["name"]?.lowercased(),
                    let codeString = attributeDict["code"],
                    let code = ScriptingDictionary.fourCharCode(codeString)
                else {
                    return
                }
                classProperties[currentClass, default: [:]][name] = code
            default:
                break
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if elementName == "class" || elementName == "class-extension", !classStack.isEmpty {
                classStack.removeLast()
            }
        }

        func schema() -> BrowserScriptingSchema? {
            guard
                let tabClass = classCodes["tab"],
                let urlProperty = classProperties["tab"]?["url"]
            else {
                return nil
            }

            let windowClass = classCodes["window"] ?? DescType(cWindow)
            let windowElements = classElements["window"] ?? []
            let spaceElements = classElements["space"] ?? []
            let windowProperties = classProperties["window"] ?? [:]
            let activeTabProperty = windowProperties["active tab"] ?? windowProperties["current tab"]
            let hasDirectWindowTabs = windowElements.contains("tab")

            let tabContainer: BrowserScriptingSchema.TabContainer
            if windowElements.contains("space"), spaceElements.contains("tab"), let spaceClass = classCodes["space"] {
                tabContainer = .space(spaceClass: spaceClass)
            } else if hasDirectWindowTabs || activeTabProperty != nil {
                tabContainer = .window
            } else {
                return nil
            }

            return BrowserScriptingSchema(
                windowClass: windowClass,
                tabContainer: tabContainer,
                tabClass: tabClass,
                urlProperty: urlProperty,
                activeTabProperty: activeTabProperty,
                hasDirectWindowTabs: hasDirectWindowTabs
            )
        }
    }
}
