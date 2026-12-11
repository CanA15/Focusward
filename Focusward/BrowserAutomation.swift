import AppKit

enum SupportedBrowser: String, CaseIterable, Hashable, Sendable {
    case safari, chrome, arc, firefox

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

enum BrowserTabTarget: Hashable, Sendable {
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
            "\(browser.displayName): \(message)"
        case .malformedResult(let browser):
            "\(browser.displayName) returned an unexpected tab list."
        }
    }
}

protocol BrowserTabAutomation: Sendable {
    func scan() async -> BrowserScanResult
    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool
    /// The page in the browser's front window, for counting time on websites. It never asks for permission and
    /// returns nil when the browser doesn't answer quickly.
    func frontTabURL(of browser: SupportedBrowser) async -> String?
}

final class BrowserAutomation: BrowserTabAutomation {
    private let safari = AppleEventBrowserAutomation(browser: .safari, fallbackSchema: .safari)
    private let chrome = AppleEventBrowserAutomation(browser: .chrome, fallbackSchema: .chrome)
    private let arc = AppleEventBrowserAutomation(browser: .arc, fallbackSchema: nil)
    private let firefox = FirefoxAccessibilityAutomation()
    private let coordinator: BrowserScanCoordinator

    init() {
        let (safari, chrome, arc, firefox) = (safari, chrome, arc, firefox)
        coordinator = BrowserScanCoordinator(scanners: [
            .safari: { try await safari.tabs() },
            .chrome: { try await chrome.tabs() },
            .arc: { try await arc.tabs() },
            .firefox: { try await firefox.tabs() },
        ])
    }

    func scan() async -> BrowserScanResult {
        await coordinator.scan()
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) async throws -> Bool {
        switch tab.browser {
        case .safari: try await safari.redirect(tab, to: destination)
        case .chrome: try await chrome.redirect(tab, to: destination)
        case .arc: try await arc.redirect(tab, to: destination)
        case .firefox: await firefox.redirect(tab, to: destination)
        }
    }

    func frontTabURL(of browser: SupportedBrowser) async -> String? {
        guard await !coordinator.isBusy(browser) else { return nil }
        switch browser {
        case .safari: return await safari.frontTabURL()
        case .chrome: return await chrome.frontTabURL()
        case .arc: return await arc.frontTabURL()
        case .firefox: return await firefox.frontTabURL()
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
            throw BrowserAutomationError.execution(browser: browser, message: "Couldn't read scripting dictionary.")
        }

        let target = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        do {
            switch schema.tabContainer {
            case .window:
                guard schema.hasDirectWindowTabs else {
                    return try activeTabSnapshots(in: target, schema: schema)
                }
                return try Self.snapshots(
                    for: browser, fromWindowTabURLs: try windowTabURLs(in: target, schema: schema))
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
        guard tab.browser == browser,
            let application = runningApplication(),
            let schema = resolveSchema(for: application)
        else {
            return false
        }

        let target = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        do {
            guard let tabObject = try tabSpecifier(for: tab.target, schema: schema) else { return false }
            let url = try propertySpecifier(schema.urlProperty, of: tabObject)

            // The tab can change after the scan. Only a tab that still shows the scanned URL moves.
            guard try getData(url, from: target).stringValue == tab.url else { return false }
            try send(
                kAESetData,
                [keyDirectObject: url, keyAEData: NSAppleEventDescriptor(string: destination.absoluteString)],
                to: target
            )
            return true
        } catch let error as NSError where Self.isMissingObject(error) || Self.isBrowserGone(error) {
            return false
        } catch {
            throw Self.automationError(error, for: browser)
        }
    }

    func frontTabURL() -> String? {
        guard let application = runningApplication(),
            let schema = resolveSchema(for: application),
            let activeTabProperty = schema.activeTabProperty
        else {
            return nil
        }

        // Only a browser Focusward may already control is asked, so counting time never shows a prompt.
        let target = NSAppleEventDescriptor(processIdentifier: application.processIdentifier)
        guard let address = target.aeDesc,
            AEDeterminePermissionToAutomateTarget(address, AEEventClass(kAECoreSuite), AEEventID(kAEGetData), false)
                == OSStatus(noErr)
        else {
            return nil
        }

        do {
            let window = try elementSpecifier(class: schema.windowClass, at: 1)
            let activeTab = try propertySpecifier(activeTabProperty, of: window)
            let reply = try send(
                kAEGetData,
                [keyDirectObject: try propertySpecifier(schema.urlProperty, of: activeTab)],
                to: target,
                interactive: false
            )
            guard reply.descriptorType != typeType, let url = reply.stringValue, !url.isEmpty else { return nil }
            return url
        } catch {
            return nil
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
            appendTabSnapshots(from: tabURLs, browser: browser, into: &snapshots) {
                .windowTab(windowIndex: windowIndex, tabIndex: $0)
            }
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
                appendTabSnapshots(from: tabURLs, browser: browser, into: &snapshots) {
                    .windowSpaceTab(windowIndex: windowIndex, spaceIndex: spaceIndex, tabIndex: $0)
                }
            }
        }
        return SpaceScan(snapshots: snapshots, emptySpaceWindowIndices: emptySpaceWindowIndices)
    }

    static func boundedElementCount(_ rawCount: Int32) -> Int {
        min(max(0, Int(rawCount)), maxElementCount)
    }

    private static func appendTabSnapshots(
        from tabURLs: NSAppleEventDescriptor,
        browser: SupportedBrowser,
        into snapshots: inout [BrowserTabSnapshot],
        makeTarget: (Int) -> BrowserTabTarget
    ) {
        for tabIndex in stride(from: 1, through: tabURLs.numberOfItems, by: 1) {
            // A tab without a page replies with "missing value" or an empty string instead of a URL.
            guard let tabURL = tabURLs.atIndex(tabIndex),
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
            if let cachedSchema, cachedSchema.bundleURL == bundleURL { return cachedSchema.schema }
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

    private func windowTabURLs(in target: NSAppleEventDescriptor, schema: BrowserScriptingSchema) throws
        -> NSAppleEventDescriptor
    {
        let everyWindow = try everySpecifier(class: schema.windowClass)
        do {
            return try getData(try urlOfEveryTab(in: everyWindow, schema: schema), from: target)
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
            let window = try elementSpecifier(class: schema.windowClass, at: index)
            do {
                windows.insert(try getData(try urlOfEveryTab(in: window, schema: schema), from: target), at: 0)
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
        let everyWindow = try everySpecifier(class: schema.windowClass)
        let everySpace = try everySpecifier(class: spaceClass, in: everyWindow)

        do {
            let reply = try getData(try urlOfEveryTab(in: everySpace, schema: schema), from: target)
            let parsed = try Self.snapshots(for: browser, fromWindowSpaceTabURLs: reply)
            var snapshots = parsed.snapshots
            for windowIndex in parsed.emptySpaceWindowIndices {
                snapshots.append(contentsOf: try fallbackWindowSnapshots(at: windowIndex, in: target, schema: schema))
            }
            return snapshots
        } catch let error as NSError where Self.shouldFallbackFromSpaceScan(error) {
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
            let window = try elementSpecifier(class: schema.windowClass, at: windowIndex)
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
                let space = try elementSpecifier(class: spaceClass, at: spaceIndex, in: window)
                do {
                    let tabURLs = try getData(try urlOfEveryTab(in: space, schema: schema), from: target)
                    guard tabURLs.descriptorType == typeAEList else {
                        throw BrowserAutomationError.malformedResult(browser: browser)
                    }
                    Self.appendTabSnapshots(from: tabURLs, browser: browser, into: &windowSnapshots) {
                        .windowSpaceTab(windowIndex: windowIndex, spaceIndex: spaceIndex, tabIndex: $0)
                    }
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
        let window = try elementSpecifier(class: schema.windowClass, at: windowIndex)
        if schema.hasDirectWindowTabs {
            do {
                let tabURLs = try getData(try urlOfEveryTab(in: window, schema: schema), from: target)
                if tabURLs.descriptorType == typeAEList {
                    var snapshots: [BrowserTabSnapshot] = []
                    Self.appendTabSnapshots(from: tabURLs, browser: browser, into: &snapshots) {
                        .windowTab(windowIndex: windowIndex, tabIndex: $0)
                    }
                    if !snapshots.isEmpty { return snapshots }
                }
            } catch let error as NSError where Self.isMissingObject(error) {
                // Continue to active tab fallback for popup windows without a tab list.
            }
        }

        if let activeTabProperty = schema.activeTabProperty,
            let snapshot = try activeTabSnapshot(
                at: windowIndex, in: target, schema: schema, activeTabProperty: activeTabProperty)
        {
            return [snapshot]
        }
        return []
    }

    private func activeTabSnapshots(in target: NSAppleEventDescriptor, schema: BrowserScriptingSchema) throws
        -> [BrowserTabSnapshot]
    {
        guard let activeTabProperty = schema.activeTabProperty else { return [] }
        let windowCount = try elementCount(of: schema.windowClass, in: .null(), target: target)
        return try stride(from: 1, through: windowCount, by: 1).compactMap { windowIndex in
            try activeTabSnapshot(at: windowIndex, in: target, schema: schema, activeTabProperty: activeTabProperty)
        }
    }

    private func activeTabSnapshot(
        at windowIndex: Int,
        in target: NSAppleEventDescriptor,
        schema: BrowserScriptingSchema,
        activeTabProperty: DescType
    ) throws -> BrowserTabSnapshot? {
        let window = try elementSpecifier(class: schema.windowClass, at: windowIndex)
        let activeTab = try propertySpecifier(activeTabProperty, of: window)
        let urlSpecifier = try propertySpecifier(schema.urlProperty, of: activeTab)
        do {
            let reply = try getData(urlSpecifier, from: target)
            guard reply.descriptorType != typeType, let url = reply.stringValue, !url.isEmpty else { return nil }
            return BrowserTabSnapshot(browser: browser, target: .windowActiveTab(windowIndex: windowIndex), url: url)
        } catch let error as NSError where Self.isMissingObject(error) {
            return nil
        }
    }

    private func tabSpecifier(for target: BrowserTabTarget, schema: BrowserScriptingSchema) throws
        -> NSAppleEventDescriptor?
    {
        switch target {
        case .windowTab(let windowIndex, let tabIndex):
            let window = try elementSpecifier(class: schema.windowClass, at: windowIndex)
            return try elementSpecifier(class: schema.tabClass, at: tabIndex, in: window)
        case .windowSpaceTab(let windowIndex, let spaceIndex, let tabIndex):
            guard case .space(let spaceClass) = schema.tabContainer else { return nil }
            let window = try elementSpecifier(class: schema.windowClass, at: windowIndex)
            let space = try elementSpecifier(class: spaceClass, at: spaceIndex, in: window)
            return try elementSpecifier(class: schema.tabClass, at: tabIndex, in: space)
        case .windowActiveTab(let windowIndex):
            guard let activeTabProperty = schema.activeTabProperty else { return nil }
            let window = try elementSpecifier(class: schema.windowClass, at: windowIndex)
            return try propertySpecifier(activeTabProperty, of: window)
        case .firefoxWindow:
            return nil
        }
    }

    private func elementCount(
        of objectClass: DescType, in container: NSAppleEventDescriptor, target: NSAppleEventDescriptor
    ) throws -> Int {
        let reply = try send(
            kAECountElements,
            [keyDirectObject: container, keyAEObjectClass: NSAppleEventDescriptor(typeCode: objectClass)],
            to: target
        )
        return Self.boundedElementCount(reply.int32Value)
    }

    private func getData(_ object: NSAppleEventDescriptor, from target: NSAppleEventDescriptor) throws
        -> NSAppleEventDescriptor
    {
        try send(kAEGetData, [keyDirectObject: object], to: target)
    }

    @discardableResult
    private func send(
        _ eventID: AEEventID,
        _ parameters: [AEKeyword: NSAppleEventDescriptor],
        to target: NSAppleEventDescriptor,
        interactive: Bool = true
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

        let reply = try event.sendEvent(
            options: interactive ? [.waitForReply, .canInteract] : [.waitForReply, .neverInteract],
            timeout: interactive ? 30 : 2
        )
        if let errorNumber = reply.paramDescriptor(forKeyword: keyErrorNumber)?.int32Value, errorNumber != 0 {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(errorNumber))
        }
        return reply.paramDescriptor(forKeyword: keyDirectObject) ?? .null()
    }

    private func requestError() -> BrowserAutomationError {
        .execution(browser: browser, message: "Couldn't build request.")
    }
}

extension AppleEventBrowserAutomation {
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
        guard let specifier = record.coerce(toDescriptorType: typeObjectSpecifier) else { throw requestError() }
        return specifier
    }

    private func elementSpecifier(
        class desiredClass: DescType,
        at index: Int,
        in container: NSAppleEventDescriptor = .null()
    ) throws -> NSAppleEventDescriptor {
        guard let position = Int32(exactly: index), position >= 1 else { throw requestError() }
        return try specifier(
            class: desiredClass, form: formAbsolutePosition, data: NSAppleEventDescriptor(int32: position),
            in: container)
    }

    private func everySpecifier(
        class desiredClass: DescType,
        in container: NSAppleEventDescriptor = .null()
    ) throws -> NSAppleEventDescriptor {
        let all = withUnsafeBytes(of: OSType(kAEAll)) {
            NSAppleEventDescriptor(descriptorType: typeAbsoluteOrdinal, bytes: $0.baseAddress, length: $0.count)
        }
        guard let all else { throw requestError() }
        return try specifier(class: desiredClass, form: formAbsolutePosition, data: all, in: container)
    }

    private func propertySpecifier(_ property: DescType, of container: NSAppleEventDescriptor) throws
        -> NSAppleEventDescriptor
    {
        try specifier(
            class: cProperty, form: formPropertyID, data: NSAppleEventDescriptor(typeCode: property), in: container)
    }

    private func urlOfEveryTab(in container: NSAppleEventDescriptor, schema: BrowserScriptingSchema) throws
        -> NSAppleEventDescriptor
    {
        try propertySpecifier(schema.urlProperty, of: try everySpecifier(class: schema.tabClass, in: container))
    }

    private static func hasOSStatus(_ error: NSError, in codes: Int...) -> Bool {
        error.domain == NSOSStatusErrorDomain && codes.contains(error.code)
    }

    private static func isBrowserGone(_ error: NSError) -> Bool {
        hasOSStatus(error, in: procNotFound, connectionInvalid)
    }

    private static func isMissingObject(_ error: NSError) -> Bool {
        hasOSStatus(error, in: errAENoSuchObject, errAEIllegalIndex)
    }

    private static func isPermissionDenied(_ error: NSError) -> Bool {
        hasOSStatus(error, in: errAEEventNotPermitted)
    }

    private static func isTimeout(_ error: NSError) -> Bool {
        hasOSStatus(error, in: errAETimeout)
    }

    static func shouldFallbackFromSpaceScan(_ error: NSError) -> Bool {
        !isBrowserGone(error) && !isPermissionDenied(error) && !isTimeout(error)
    }

    private static func automationError(_ error: Error, for browser: SupportedBrowser) -> Error {
        if error is BrowserAutomationError { return error }
        let nsError = error as NSError
        guard nsError.domain == NSOSStatusErrorDomain else { return error }
        let message =
            nsError.code == errAEEventNotPermitted
            ? "Permission denied. Allow Focusward in System Settings → Privacy & Security → Automation."
            : nsError.localizedDescription
        return BrowserAutomationError.execution(browser: browser, message: message)
    }
}
