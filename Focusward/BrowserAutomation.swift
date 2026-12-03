import AppKit
import Carbon

enum SupportedBrowser: String, CaseIterable, Hashable, Sendable {
    case safari
    case chrome
    case arc
    case firefox

    var displayName: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .arc: "Arc"
        case .firefox: "Firefox"
        }
    }

    var bundleIdentifier: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .arc: "company.thebrowser.Browser"
        case .firefox: "org.mozilla.firefox"
        }
    }
}

enum BrowserTabTarget: Equatable, Sendable {
    case windowTab(windowIndex: Int, tabIndex: Int)
    case windowSpaceTab(windowIndex: Int, spaceIndex: Int, tabIndex: Int)
    case windowActiveTab(windowIndex: Int)
    case firefoxWindow(processID: pid_t, windowIndex: Int)
}

struct BrowserTabSnapshot: Equatable, Sendable {
    let browser: SupportedBrowser
    let target: BrowserTabTarget
    let url: String
}

struct BrowserScanResult: Equatable, Sendable {
    let tabs: [BrowserTabSnapshot]
    let errors: [String]
}

enum BrowserAutomationError: LocalizedError, Equatable {
    case execution(browser: SupportedBrowser, message: String)
    case malformedResult(browser: SupportedBrowser)

    var errorDescription: String? {
        switch self {
        case .execution(let browser, let message):
            "\(browser.displayName) automation failed: \(message)"
        case .malformedResult(let browser):
            "\(browser.displayName) returned an unexpected tab list."
        }
    }
}

protocol BrowserTabAutomation: Sendable {
    func scan() async -> BrowserScanResult
    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool
}

final class BrowserAutomation: BrowserTabAutomation {
    private let safari = AppleEventBrowserAutomation(browser: .safari, fallbackSchema: .safari)
    private let chrome = AppleEventBrowserAutomation(browser: .chrome, fallbackSchema: .chrome)
    private let arc = AppleEventBrowserAutomation(browser: .arc, fallbackSchema: nil)
    private let firefox = FirefoxAccessibilityAutomation()

    func scan() async -> BrowserScanResult {
        // Each browser runs on its own queue, so a permission prompt in one browser does not delay the others.
        let results = await withTaskGroup(of: (Int, [BrowserTabSnapshot], String?).self) { group in
            group.addTask { await Self.collect(index: 0) { try await self.safari.tabs() } }
            group.addTask { await Self.collect(index: 1) { try await self.chrome.tabs() } }
            group.addTask { await Self.collect(index: 2) { try await self.arc.tabs() } }
            group.addTask { await Self.collect(index: 3) { try await self.firefox.tabs() } }

            var collected: [(Int, [BrowserTabSnapshot], String?)] = []
            for await item in group {
                collected.append(item)
            }
            return collected.sorted { $0.0 < $1.0 }
        }

        let tabs = results.flatMap(\.1)
        let errors = results.compactMap(\.2)
        return BrowserScanResult(tabs: tabs, errors: errors)
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool {
        switch tab.browser {
        case .safari:
            try await safari.redirect(tab, to: destination)
        case .chrome:
            try await chrome.redirect(tab, to: destination)
        case .arc:
            try await arc.redirect(tab, to: destination)
        case .firefox:
            await firefox.redirect(tab, to: destination)
        }
    }

    private static func collect(
        index: Int,
        operation: () async throws -> [BrowserTabSnapshot]
    ) async -> (Int, [BrowserTabSnapshot], String?) {
        do {
            return (index, try await operation(), nil)
        } catch {
            return (index, [], error.localizedDescription)
        }
    }
}

// Apple Events wait for the browser, and a permission prompt can hold a request for a long time.
// Each actor runs on its own queue, so waiting never blocks the main thread or another browser.
actor AppleEventBrowserAutomation {
    static let maxElementCount = 1_000

    struct SpaceScan: Equatable {
        let snapshots: [BrowserTabSnapshot]
        let emptySpaceWindowIndices: [Int]
    }

    private let browser: SupportedBrowser
    private let fallbackSchema: BrowserScriptingSchema?
    private let queue: DispatchSerialQueue
    private var cachedSchema: (bundleURL: URL, schema: BrowserScriptingSchema)?

    init(browser: SupportedBrowser, fallbackSchema: BrowserScriptingSchema?) {
        self.browser = browser
        self.fallbackSchema = fallbackSchema
        self.queue = DispatchSerialQueue(label: "app.focusward.local.\(browser.rawValue)-automation")
    }

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    func tabs() throws -> [BrowserTabSnapshot] {
        guard let application = runningApplication() else { return [] }
        guard let schema = resolveSchema(for: application) else {
            throw BrowserAutomationError.execution(
                browser: browser,
                message: "Could not read the scripting dictionary."
            )
        }

        let target = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        do {
            switch schema.tabContainer {
            case .window:
                if schema.hasDirectWindowTabs {
                    let reply = try windowTabURLs(in: target, schema: schema)
                    return try Self.snapshots(for: browser, fromWindowTabURLs: reply)
                }
                return try activeTabSnapshots(in: target, schema: schema)

            case .space(let spaceClass):
                return try spaceTabSnapshots(in: target, schema: schema, spaceClass: spaceClass)
            }
        } catch let error as NSError where Self.isBrowserGone(error) {
            return []
        } catch {
            throw Self.automationError(error, for: browser)
        }
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) throws -> Bool {
        guard tab.browser == browser else { return false }
        guard let application = runningApplication() else { return false }
        guard let schema = resolveSchema(for: application) else { return false }

        let target = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        do {
            guard let tabObject = try tabSpecifier(for: tab.target, schema: schema) else {
                return false
            }
            let url = try urlProperty(of: tabObject, schema: schema)

            // The tab can change after the scan. Only a tab that still shows the scanned URL moves.
            guard try send(kAEGetData, [keyDirectObject: url], to: target).stringValue == tab.url else {
                return false
            }
            let destinationURL = NSAppleEventDescriptor(string: destination.absoluteString)
            try send(kAESetData, [keyDirectObject: url, keyAEData: destinationURL], to: target)
            return true
        } catch let error as NSError where Self.isMissingObject(error) || Self.isBrowserGone(error) {
            return false
        } catch {
            throw Self.automationError(error, for: browser)
        }
    }

    static func snapshots(
        for browser: SupportedBrowser,
        fromWindowTabURLs reply: NSAppleEventDescriptor
    ) throws -> [BrowserTabSnapshot] {
        guard reply.descriptorType == typeAEList else {
            throw BrowserAutomationError.malformedResult(browser: browser)
        }

        var snapshots: [BrowserTabSnapshot] = []
        for windowIndex in stride(from: 1, through: reply.numberOfItems, by: 1) {
            guard let tabURLs = reply.atIndex(windowIndex), tabURLs.descriptorType == typeAEList else {
                throw BrowserAutomationError.malformedResult(browser: browser)
            }
            appendTabSnapshots(
                from: tabURLs,
                browser: browser,
                makeTarget: { .windowTab(windowIndex: windowIndex, tabIndex: $0) },
                into: &snapshots
            )
        }
        return snapshots
    }

    static func snapshots(
        for browser: SupportedBrowser,
        fromWindowSpaceTabURLs reply: NSAppleEventDescriptor
    ) throws -> SpaceScan {
        guard reply.descriptorType == typeAEList else {
            throw BrowserAutomationError.malformedResult(browser: browser)
        }

        var snapshots: [BrowserTabSnapshot] = []
        var emptySpaceWindowIndices: [Int] = []

        for windowIndex in stride(from: 1, through: reply.numberOfItems, by: 1) {
            guard let spaceList = reply.atIndex(windowIndex), spaceList.descriptorType == typeAEList else {
                throw BrowserAutomationError.malformedResult(browser: browser)
            }
            if spaceList.numberOfItems == 0 {
                emptySpaceWindowIndices.append(windowIndex)
                continue
            }
            for spaceIndex in stride(from: 1, through: spaceList.numberOfItems, by: 1) {
                guard let tabURLs = spaceList.atIndex(spaceIndex), tabURLs.descriptorType == typeAEList else {
                    throw BrowserAutomationError.malformedResult(browser: browser)
                }
                appendTabSnapshots(
                    from: tabURLs,
                    browser: browser,
                    makeTarget: {
                        .windowSpaceTab(windowIndex: windowIndex, spaceIndex: spaceIndex, tabIndex: $0)
                    },
                    into: &snapshots
                )
            }
        }
        return SpaceScan(snapshots: snapshots, emptySpaceWindowIndices: emptySpaceWindowIndices)
    }

    private static func appendTabSnapshots(
        from tabURLs: NSAppleEventDescriptor,
        browser: SupportedBrowser,
        makeTarget: (Int) -> BrowserTabTarget,
        into snapshots: inout [BrowserTabSnapshot]
    ) {
        for tabIndex in stride(from: 1, through: tabURLs.numberOfItems, by: 1) {
            // A tab without a page replies with "missing value" or an empty string instead of a URL.
            guard
                let tabURL = tabURLs.atIndex(tabIndex),
                tabURL.descriptorType != typeType,
                let url = tabURL.stringValue,
                !url.isEmpty
            else {
                continue
            }
            snapshots.append(BrowserTabSnapshot(browser: browser, target: makeTarget(tabIndex), url: url))
        }
    }

    private func resolveSchema(for application: NSRunningApplication) -> BrowserScriptingSchema? {
        if let bundleURL = application.bundleURL {
            if let cachedSchema, cachedSchema.bundleURL == bundleURL {
                return cachedSchema.schema
            }
            if let loaded = ScriptingDictionary.load(from: bundleURL) {
                cachedSchema = (bundleURL, loaded)
                return loaded
            }
        }
        return fallbackSchema
    }

    // A request to a process identifier never launches the browser.
    private func runningApplication() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: browser.bundleIdentifier)
            .first { !$0.isTerminated }
    }

    private func windowTabURLs(
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema
    ) throws -> NSAppleEventDescriptor {
        let everyWindow = try specifier(
            class: schema.windowClass,
            form: formAbsolutePosition,
            data: every(),
            in: .null()
        )
        do {
            return try send(kAEGetData, [keyDirectObject: urlOfEveryTab(in: everyWindow, schema: schema)], to: target)
        } catch let error as NSError where Self.isMissingObject(error) {
            // A window without tabs, such as a Settings window, fails the request for all windows.
            return try windowTabURLsWindowByWindow(in: target, schema: schema)
        }
    }

    private func windowTabURLsWindowByWindow(
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema
    ) throws -> NSAppleEventDescriptor {
        let count = try elementCount(of: schema.windowClass, in: .null(), target: target)
        let windows = NSAppleEventDescriptor.list()
        for index in stride(from: 1, through: count, by: 1) {
            let urlOfEveryTab = try urlOfEveryTab(in: windowSpecifier(at: index, schema: schema), schema: schema)
            do {
                windows.insert(try send(kAEGetData, [keyDirectObject: urlOfEveryTab], to: target), at: 0)
            } catch let error as NSError where Self.isMissingObject(error) {
                windows.insert(NSAppleEventDescriptor.list(), at: 0)
            }
        }
        return windows
    }

    private func spaceTabSnapshots(
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema,
        spaceClass: DescType
    ) throws -> [BrowserTabSnapshot] {
        let everyWindow = try specifier(
            class: schema.windowClass,
            form: formAbsolutePosition,
            data: every(),
            in: .null()
        )
        let everySpace = try specifier(
            class: spaceClass,
            form: formAbsolutePosition,
            data: every(),
            in: everyWindow
        )

        do {
            let reply = try send(
                kAEGetData,
                [keyDirectObject: urlOfEveryTab(in: everySpace, schema: schema)],
                to: target
            )
            let parsed = try Self.snapshots(for: browser, fromWindowSpaceTabURLs: reply)
            var snapshots = parsed.snapshots
            for windowIndex in parsed.emptySpaceWindowIndices {
                snapshots.append(contentsOf: try fallbackWindowSnapshots(at: windowIndex, in: target, schema: schema))
            }
            return snapshots
        } catch let error as NSError where !Self.isBrowserGone(error) && !Self.isPermissionDenied(error) {
            return try spaceTabSnapshotsWindowByWindow(in: target, schema: schema, spaceClass: spaceClass)
        }
    }

    private func spaceTabSnapshotsWindowByWindow(
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema,
        spaceClass: DescType
    ) throws -> [BrowserTabSnapshot] {
        let windowCount = try elementCount(of: schema.windowClass, in: .null(), target: target)
        var snapshots: [BrowserTabSnapshot] = []

        for windowIndex in stride(from: 1, through: windowCount, by: 1) {
            let window = try windowSpecifier(at: windowIndex, schema: schema)
            let spaceCount: Int
            do {
                spaceCount = try elementCount(of: spaceClass, in: window, target: target)
            } catch let error as NSError where Self.isMissingObject(error) {
                spaceCount = 0
            }

            if spaceCount == 0 {
                snapshots.append(contentsOf: try fallbackWindowSnapshots(at: windowIndex, in: target, schema: schema))
                continue
            }

            var windowSnapshots: [BrowserTabSnapshot] = []
            for spaceIndex in stride(from: 1, through: spaceCount, by: 1) {
                let space = try spaceSpecifier(at: spaceIndex, in: window, spaceClass: spaceClass)
                do {
                    let tabURLs = try send(
                        kAEGetData,
                        [keyDirectObject: urlOfEveryTab(in: space, schema: schema)],
                        to: target
                    )
                    guard tabURLs.descriptorType == typeAEList else {
                        throw BrowserAutomationError.malformedResult(browser: browser)
                    }
                    Self.appendTabSnapshots(
                        from: tabURLs,
                        browser: browser,
                        makeTarget: {
                            .windowSpaceTab(windowIndex: windowIndex, spaceIndex: spaceIndex, tabIndex: $0)
                        },
                        into: &windowSnapshots
                    )
                } catch let error as NSError where Self.isMissingObject(error) {
                    continue
                }
            }
            if windowSnapshots.isEmpty {
                snapshots.append(contentsOf: try fallbackWindowSnapshots(at: windowIndex, in: target, schema: schema))
            } else {
                snapshots.append(contentsOf: windowSnapshots)
            }
        }
        return snapshots
    }

    private func fallbackWindowSnapshots(
        at windowIndex: Int,
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema
    ) throws -> [BrowserTabSnapshot] {
        let window = try windowSpecifier(at: windowIndex, schema: schema)
        if schema.hasDirectWindowTabs {
            do {
                let tabURLs = try send(
                    kAEGetData,
                    [keyDirectObject: urlOfEveryTab(in: window, schema: schema)],
                    to: target
                )
                if tabURLs.descriptorType == typeAEList {
                    var snapshots: [BrowserTabSnapshot] = []
                    Self.appendTabSnapshots(
                        from: tabURLs,
                        browser: browser,
                        makeTarget: { .windowTab(windowIndex: windowIndex, tabIndex: $0) },
                        into: &snapshots
                    )
                    if !snapshots.isEmpty {
                        return snapshots
                    }
                }
            } catch let error as NSError where Self.isMissingObject(error) {
                // Continue to active tab fallback for popup windows without a tab list.
            }
        }

        if let activeTabProperty = schema.activeTabProperty,
           let snapshot = try activeTabSnapshot(at: windowIndex, in: target, schema: schema, activeTabProperty: activeTabProperty)
        {
            return [snapshot]
        }
        return []
    }

    private func activeTabSnapshots(
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema
    ) throws -> [BrowserTabSnapshot] {
        guard let activeTabProperty = schema.activeTabProperty else { return [] }
        let windowCount = try elementCount(of: schema.windowClass, in: .null(), target: target)
        var snapshots: [BrowserTabSnapshot] = []
        for windowIndex in stride(from: 1, through: windowCount, by: 1) {
            if let snapshot = try activeTabSnapshot(
                at: windowIndex,
                in: target,
                schema: schema,
                activeTabProperty: activeTabProperty
            ) {
                snapshots.append(snapshot)
            }
        }
        return snapshots
    }

    private func activeTabSnapshot(
        at windowIndex: Int,
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema,
        activeTabProperty: DescType
    ) throws -> BrowserTabSnapshot? {
        let window = try windowSpecifier(at: windowIndex, schema: schema)
        let activeTab = try activeTabSpecifier(in: window, property: activeTabProperty)
        let urlSpecifier = try urlProperty(of: activeTab, schema: schema)
        do {
            let reply = try send(kAEGetData, [keyDirectObject: urlSpecifier], to: target)
            guard reply.descriptorType != typeType, let url = reply.stringValue, !url.isEmpty else {
                return nil
            }
            return BrowserTabSnapshot(
                browser: browser,
                target: .windowActiveTab(windowIndex: windowIndex),
                url: url
            )
        } catch let error as NSError where Self.isMissingObject(error) {
            return nil
        }
    }

    private func tabSpecifier(
        for target: BrowserTabTarget,
        schema: BrowserScriptingSchema
    ) throws -> NSAppleEventDescriptor? {
        switch target {
        case .windowTab(let windowIndex, let tabIndex):
            let window = try windowSpecifier(at: windowIndex, schema: schema)
            return try tabSpecifier(at: tabIndex, in: window, schema: schema)

        case .windowSpaceTab(let windowIndex, let spaceIndex, let tabIndex):
            guard case .space(let spaceClass) = schema.tabContainer else { return nil }
            let window = try windowSpecifier(at: windowIndex, schema: schema)
            let space = try spaceSpecifier(at: spaceIndex, in: window, spaceClass: spaceClass)
            return try tabSpecifier(at: tabIndex, in: space, schema: schema)

        case .windowActiveTab(let windowIndex):
            guard let activeTabProperty = schema.activeTabProperty else { return nil }
            let window = try windowSpecifier(at: windowIndex, schema: schema)
            return try activeTabSpecifier(in: window, property: activeTabProperty)

        case .firefoxWindow:
            return nil
        }
    }

    static func boundedElementCount(_ rawCount: Int32) -> Int {
        min(max(0, Int(rawCount)), maxElementCount)
    }

    private func elementCount(
        of objectClass: DescType,
        in container: NSAppleEventDescriptor,
        target: NSAppleEventDescriptor
    ) throws -> Int {
        let descriptor = NSAppleEventDescriptor(typeCode: objectClass)
        let reply = try send(
            kAECountElements,
            [keyDirectObject: container, keyAEObjectClass: descriptor],
            to: target
        )
        return Self.boundedElementCount(reply.int32Value)
    }

    @discardableResult
    private func send(
        _ eventID: AEEventID,
        _ parameters: [AEKeyword: NSAppleEventDescriptor],
        to target: NSAppleEventDescriptor
    ) throws -> NSAppleEventDescriptor {
        let event = NSAppleEventDescriptor.appleEvent(
            withEventClass: kAECoreSuite,
            eventID: eventID,
            targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID),
            transactionID: AETransactionID(kAnyTransactionID)
        )
        for (keyword, value) in parameters {
            event.setParam(value, forKeyword: keyword)
        }

        let reply = try event.sendEvent(options: [.waitForReply, .canInteract], timeout: 30)
        if let errorNumber = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, errorNumber != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errorNumber))
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject) ?? NSAppleEventDescriptor.null()
    }

    private func requestError() -> BrowserAutomationError {
        .execution(browser: browser, message: "Could not build a \(browser.displayName) request.")
    }

    private func specifier(
        class desiredClass: DescType,
        form: Int,
        data: NSAppleEventDescriptor,
        in container: NSAppleEventDescriptor
    ) throws -> NSAppleEventDescriptor {
        let record = NSAppleEventDescriptor.record()
        record.setDescriptor(NSAppleEventDescriptor(typeCode: desiredClass), forKeyword: AEKeyword(keyAEDesiredClass))
        record.setDescriptor(container, forKeyword: AEKeyword(keyAEContainer))
        record.setDescriptor(NSAppleEventDescriptor(enumCode: OSType(form)), forKeyword: AEKeyword(keyAEKeyForm))
        record.setDescriptor(data, forKeyword: AEKeyword(keyAEKeyData))
        guard let specifier = record.coerce(toDescriptorType: typeObjectSpecifier) else {
            throw requestError()
        }
        return specifier
    }

    private func positionDescriptor(for index: Int) throws -> NSAppleEventDescriptor {
        guard let position = Int32(exactly: index), position >= 1 else {
            throw requestError()
        }
        return NSAppleEventDescriptor(int32: position)
    }

    private func windowSpecifier(at index: Int, schema: BrowserScriptingSchema) throws -> NSAppleEventDescriptor {
        let position = try positionDescriptor(for: index)
        return try specifier(class: schema.windowClass, form: formAbsolutePosition, data: position, in: .null())
    }

    private func spaceSpecifier(
        at index: Int,
        in window: NSAppleEventDescriptor,
        spaceClass: DescType
    ) throws -> NSAppleEventDescriptor {
        let position = try positionDescriptor(for: index)
        return try specifier(class: spaceClass, form: formAbsolutePosition, data: position, in: window)
    }

    private func tabSpecifier(
        at index: Int,
        in container: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema
    ) throws -> NSAppleEventDescriptor {
        let position = try positionDescriptor(for: index)
        return try specifier(class: schema.tabClass, form: formAbsolutePosition, data: position, in: container)
    }

    private func activeTabSpecifier(
        in window: NSAppleEventDescriptor,
        property: DescType
    ) throws -> NSAppleEventDescriptor {
        let descriptor = NSAppleEventDescriptor(typeCode: property)
        return try specifier(class: cProperty, form: formPropertyID, data: descriptor, in: window)
    }

    private func urlOfEveryTab(
        in container: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema
    ) throws -> NSAppleEventDescriptor {
        let allTabs = try specifier(
            class: schema.tabClass,
            form: formAbsolutePosition,
            data: every(),
            in: container
        )
        return try urlProperty(of: allTabs, schema: schema)
    }

    private func urlProperty(
        of tab: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema
    ) throws -> NSAppleEventDescriptor {
        let property = NSAppleEventDescriptor(typeCode: schema.urlProperty)
        return try specifier(class: cProperty, form: formPropertyID, data: property, in: tab)
    }

    private func every() throws -> NSAppleEventDescriptor {
        let all = withUnsafeBytes(of: OSType(kAEAll)) {
            NSAppleEventDescriptor(descriptorType: typeAbsoluteOrdinal, bytes: $0.baseAddress, length: $0.count)
        }
        guard let all else { throw requestError() }
        return all
    }

    private static func isBrowserGone(_ error: NSError) -> Bool {
        error.domain == NSOSStatusErrorDomain && [procNotFound, connectionInvalid].contains(error.code)
    }

    private static func isMissingObject(_ error: NSError) -> Bool {
        error.domain == NSOSStatusErrorDomain && [errAENoSuchObject, errAEIllegalIndex].contains(error.code)
    }

    private static func isPermissionDenied(_ error: NSError) -> Bool {
        error.domain == NSOSStatusErrorDomain && error.code == errAEEventNotPermitted
    }

    private static func automationError(_ error: Error, for browser: SupportedBrowser) -> Error {
        if error is BrowserAutomationError {
            return error
        }
        let nsError = error as NSError
        guard nsError.domain == NSOSStatusErrorDomain else { return error }
        if nsError.code == errAEEventNotPermitted {
            return BrowserAutomationError.execution(
                browser: browser,
                message: "Permission was denied. Allow Focusward to control \(browser.displayName) in Privacy & Security → Automation."
            )
        }
        return BrowserAutomationError.execution(browser: browser, message: nsError.localizedDescription)
    }
}
