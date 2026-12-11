import AppKit
import ApplicationServices
import Carbon

// Firefox does not expose tabs through Apple Events. Focusward reads and redirects active Firefox
// window tabs through the macOS Accessibility API on a background queue.
actor FirefoxAccessibilityAutomation {
    private static let domIdentifierAttribute = "AXDOMIdentifier"
    private static let manualAccessibilityAttribute = "AXManualAccessibility"
    private static let enhancedUserInterfaceAttribute = "AXEnhancedUserInterface"
    private static let trustedCheckOptionPromptKey = "AXTrustedCheckOptionPrompt"
    private static let webAreaRole = "AXWebArea"
    private static let axTimeoutSeconds: Float = 2
    private static let windowInspectionTimeout: Duration = .seconds(2)
    private static let maxWindows = 100
    private static let maxTraversalDepth = 16
    private static let maxVisitedElements = 600

    private let queue = DispatchSerialQueue(label: "app.focusward.local.firefox-automation")
    private var hasPromptedForAccessibility = false
    private var enhancedAccessibilityPID: pid_t?

    init() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), Self.axTimeoutSeconds)
    }

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    func tabs() throws -> [BrowserTabSnapshot] {
        guard let application = runningFirefox() else { return [] }
        guard ensureAccessibilityTrusted() else {
            throw BrowserAutomationError.execution(
                browser: .firefox,
                message: "Permission needed. Allow Focusward in System Settings → Privacy & Security → Accessibility."
            )
        }

        let pid = application.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        let windows = Array(Self.axWindows(of: appElement).prefix(Self.maxWindows))
        guard !windows.isEmpty else { return [] }

        var snapshots: [BrowserTabSnapshot] = []
        var sawBrowserStructure = false
        let deadline = ContinuousClock.now + Self.windowInspectionTimeout

        for (offset, window) in windows.enumerated() {
            guard ContinuousClock.now < deadline else { break }
            let inspection = Self.inspectWindow(window, needsAddressBar: false, deadline: deadline)
            if inspection.hasWebArea || inspection.addressBar != nil { sawBrowserStructure = true }
            if let url = inspection.url {
                snapshots.append(
                    BrowserTabSnapshot(
                        browser: .firefox,
                        target: .firefoxWindow(processID: pid, windowIndex: offset + 1),
                        url: url
                    ))
            }
        }

        if !sawBrowserStructure { enableAccessibilityTree(of: appElement, pid: pid) }
        return snapshots
    }

    /// The page in the focused Firefox window. Counting time never asks for Accessibility access.
    func frontTabURL() -> String? {
        guard AXIsProcessTrusted(), let application = runningFirefox() else { return nil }
        let pid = application.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        guard
            let window = Self.axElement(from: Self.copyAttribute(kAXFocusedWindowAttribute, of: appElement))
                ?? Self.axElement(from: Self.copyAttribute(kAXMainWindowAttribute, of: appElement))
        else {
            return nil
        }
        let inspection = Self.inspectWindow(window, needsAddressBar: false)
        if !inspection.hasWebArea && inspection.addressBar == nil { enableAccessibilityTree(of: appElement, pid: pid) }
        return inspection.url
    }

    // Firefox builds its full macOS accessibility tree lazily. Enable it once per process if needed.
    private func enableAccessibilityTree(of appElement: AXUIElement, pid: pid_t) {
        guard enhancedAccessibilityPID != pid else { return }
        Self.setAttribute(Self.manualAccessibilityAttribute, of: appElement, to: kCFBooleanTrue)
        Self.setAttribute(Self.enhancedUserInterfaceAttribute, of: appElement, to: kCFBooleanTrue)
        enhancedAccessibilityPID = pid
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) -> Bool {
        guard tab.browser == .firefox,
            case .firefoxWindow(let processID, let windowIndex) = tab.target,
            AXIsProcessTrusted(),
            let application = runningFirefox(),
            application.processIdentifier == processID
        else {
            return false
        }

        let windows = Self.axWindows(of: AXUIElementCreateApplication(processID))
        guard windowIndex >= 1, windowIndex <= Self.maxWindows, windowIndex <= windows.count else { return false }

        let window = windows[windowIndex - 1]
        let inspection = Self.inspectWindow(window, needsAddressBar: true)
        guard inspection.url == tab.url, let addressBar = inspection.addressBar else { return false }

        let mainStatus = Self.setAttribute(kAXMainAttribute, of: window, to: kCFBooleanTrue)
        let focusStatus = Self.setAttribute(kAXFocusedAttribute, of: addressBar, to: kCFBooleanTrue)
        let supportsConfirm = Self.supportsAction(kAXConfirmAction, on: addressBar)
        guard
            Self.canPrepareRedirect(focusSucceeded: focusStatus == .success, supportsConfirm: supportsConfirm),
            Self.setAttribute(kAXValueAttribute, of: addressBar, to: destination.absoluteString as CFTypeRef)
                == .success
        else {
            return false
        }

        if supportsConfirm,
            AXUIElementPerformAction(addressBar, kAXConfirmAction as CFString) == .success
        {
            return true
        }

        // Verify the window and address bar still hold focus and the shield URL before posting Return.
        let isWindowMain = mainStatus == .success && Self.boolAttribute(kAXMainAttribute, of: window)
        let isAddressBarFocused = focusStatus == .success && Self.boolAttribute(kAXFocusedAttribute, of: addressBar)
        guard
            Self.canSubmitWithReturnKey(
                isWindowMain: isWindowMain,
                isAddressBarFocused: isAddressBarFocused,
                addressBarValue: Self.stringAttribute(kAXValueAttribute, of: addressBar),
                expectedDestination: destination.absoluteString
            )
        else {
            return false
        }

        return Self.postReturnKey(to: processID)
    }

    static func normalizeCandidateURL(_ rawValue: String) -> String? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }

        if trimmed.contains("://") {
            guard let scheme = URL(string: trimmed)?.scheme?.lowercased(),
                scheme == "http" || scheme == "https",
                let host = DomainMatcher.hostname(from: trimmed),
                host.contains(".")
            else {
                return nil
            }
            return trimmed
        }

        let lowercased = trimmed.lowercased()
        let ignoredPrefixes = ["about:", "file:", "data:", "blob:", "javascript:", "view-source:", "mailto:"]
        guard !ignoredPrefixes.contains(where: { lowercased.hasPrefix($0) }) else { return nil }

        let candidate = "https://\(trimmed)"
        guard let host = DomainMatcher.hostname(from: candidate), host.contains(".") else { return nil }
        return candidate
    }

    static func selectTabURL(webAreaURL: String?, addressBarValue: String?, isAddressBarFocused: Bool) -> String? {
        if let webAreaURL, let normalized = normalizeCandidateURL(webAreaURL) { return normalized }
        guard !isAddressBarFocused, let addressBarValue else { return nil }
        return normalizeCandidateURL(addressBarValue)
    }

    static func addressBarPriority(
        role: String,
        domIdentifier: String?,
        isInsideToolbar: Bool,
        isValueSettable: Bool,
        value: String?
    ) -> Int {
        guard role == kAXTextFieldRole || role == kAXComboBoxRole, isValueSettable else { return 0 }
        if domIdentifier == "urlbar-input" { return role == kAXTextFieldRole ? 100 : 90 }
        if domIdentifier?.lowercased().contains("search") == true { return 0 }
        guard isInsideToolbar, value.flatMap(normalizeCandidateURL) != nil else { return 0 }
        return role == kAXTextFieldRole ? 70 : 60
    }

    static func canUseAddressBarCandidate(priority: Int, candidateValue: String?, webAreaURL: String?) -> Bool {
        guard priority > 0 else { return false }
        if priority >= 90 { return true }
        guard let webAreaHost = webAreaURL.flatMap(normalizeCandidateURL).flatMap(DomainMatcher.normalizeRule) else {
            return true
        }
        guard let candidateHost = candidateValue.flatMap(normalizeCandidateURL).flatMap(DomainMatcher.normalizeRule)
        else {
            return false
        }
        return candidateHost == webAreaHost
    }

    static func canPrepareRedirect(focusSucceeded: Bool, supportsConfirm: Bool) -> Bool {
        focusSucceeded || supportsConfirm
    }

    static func canSubmitWithReturnKey(
        isWindowMain: Bool,
        isAddressBarFocused: Bool,
        addressBarValue: String?,
        expectedDestination: String
    ) -> Bool {
        isWindowMain && isAddressBarFocused && addressBarValue == expectedDestination
    }

    private struct WindowInspection {
        let url: String?
        let addressBar: AXUIElement?
        let hasWebArea: Bool
    }

    private struct AddressBarCandidate {
        let element: AXUIElement
        let priority: Int
        let value: String?
        let isFocused: Bool
    }

    private func runningFirefox() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: SupportedBrowser.firefox.bundleIdentifier)
            .first { !$0.isTerminated }
    }

    private func ensureAccessibilityTrusted() -> Bool {
        if AXIsProcessTrusted() {
            hasPromptedForAccessibility = false
            return true
        }
        guard !hasPromptedForAccessibility else { return false }
        hasPromptedForAccessibility = true
        return AXIsProcessTrustedWithOptions([Self.trustedCheckOptionPromptKey: true] as CFDictionary)
    }

    private static func inspectWindow(
        _ window: AXUIElement,
        needsAddressBar: Bool,
        deadline: ContinuousClock.Instant = ContinuousClock.now + windowInspectionTimeout
    ) -> WindowInspection {
        var queue: [(element: AXUIElement, depth: Int, isInsideToolbar: Bool)] = [(window, 0, false)]
        var head = 0
        var visited = 0
        var webAreaURL: String?
        var hasWebArea = false
        var bestAddressBar: AddressBarCandidate?

        while head < queue.count, visited < maxVisitedElements, ContinuousClock.now < deadline {
            let current = queue[head]
            head += 1
            visited += 1

            let role = stringAttribute(kAXRoleAttribute, of: current.element)
            if role == webAreaRole {
                hasWebArea = true
                if webAreaURL == nil,
                    let candidate = urlAttribute(kAXURLAttribute, of: current.element),
                    !candidate.isEmpty
                {
                    webAreaURL = candidate
                }
                if webAreaURL != nil && !needsAddressBar { break }
                // Never traverse inside web page content.
                continue
            }

            let isInsideToolbar = current.isInsideToolbar || role == kAXToolbarRole
            if let role {
                bestAddressBar = bestAddressBarCandidate(
                    for: current.element,
                    role: role,
                    isInsideToolbar: isInsideToolbar,
                    currentBest: bestAddressBar
                )
            }

            guard current.depth < maxTraversalDepth else { continue }
            for child in axElements(from: copyAttribute(kAXChildrenAttribute, of: current.element)) {
                queue.append((child, current.depth + 1, isInsideToolbar))
            }
        }

        let validatedAddressBar = bestAddressBar.flatMap {
            canUseAddressBarCandidate(priority: $0.priority, candidateValue: $0.value, webAreaURL: webAreaURL)
                ? $0 : nil
        }
        let selectedURL = selectTabURL(
            webAreaURL: webAreaURL,
            addressBarValue: validatedAddressBar?.value,
            isAddressBarFocused: validatedAddressBar?.isFocused ?? false
        )
        return WindowInspection(url: selectedURL, addressBar: validatedAddressBar?.element, hasWebArea: hasWebArea)
    }

    private static func bestAddressBarCandidate(
        for element: AXUIElement,
        role: String,
        isInsideToolbar: Bool,
        currentBest: AddressBarCandidate?
    ) -> AddressBarCandidate? {
        guard role == kAXTextFieldRole || role == kAXComboBoxRole else { return currentBest }
        let domIdentifier = stringAttribute(domIdentifierAttribute, of: element)
        guard
            domIdentifier == "urlbar-input" || isInsideToolbar,
            isAttributeSettable(kAXValueAttribute, of: element)
        else {
            return currentBest
        }

        let value = stringAttribute(kAXValueAttribute, of: element)
        let priority = addressBarPriority(
            role: role,
            domIdentifier: domIdentifier,
            isInsideToolbar: isInsideToolbar,
            isValueSettable: true,
            value: value
        )
        guard priority > (currentBest?.priority ?? 0) else { return currentBest }

        let isFocused = boolAttribute(kAXFocusedAttribute, of: element)
        return AddressBarCandidate(element: element, priority: priority, value: value, isFocused: isFocused)
    }

    private static func axWindows(of appElement: AXUIElement) -> [AXUIElement] {
        let windows = axElements(from: copyAttribute(kAXWindowsAttribute, of: appElement))
        if !windows.isEmpty { return windows }
        return axElement(from: copyAttribute(kAXFocusedWindowAttribute, of: appElement)).map { [$0] } ?? []
    }

    @discardableResult
    private static func setAttribute(_ attribute: String, of element: AXUIElement, to value: CFTypeRef) -> AXError {
        AXUIElementSetAttributeValue(element, attribute as CFString, value)
    }

    private static func copyAttribute(_ attribute: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }

    private static func stringAttribute(_ attribute: String, of element: AXUIElement) -> String? {
        copyAttribute(attribute, of: element) as? String
    }

    private static func urlAttribute(_ attribute: String, of element: AXUIElement) -> String? {
        guard let value = copyAttribute(attribute, of: element) else { return nil }
        return (value as? URL)?.absoluteString ?? (value as? String)
    }

    private static func boolAttribute(_ attribute: String, of element: AXUIElement) -> Bool {
        (copyAttribute(attribute, of: element) as? NSNumber)?.boolValue ?? false
    }

    private static func isAttributeSettable(_ attribute: String, of element: AXUIElement) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success
            && settable.boolValue
    }

    private static func supportsAction(_ action: String, on element: AXUIElement) -> Bool {
        var actions: CFArray?
        return AXUIElementCopyActionNames(element, &actions) == .success
            && (actions as? [String])?.contains(action) == true
    }

    private static func postReturnKey(to processID: pid_t) -> Bool {
        guard let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Return), keyDown: true),
            let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Return), keyDown: false)
        else {
            return false
        }
        // Clear modifiers so held keys cannot turn Return into a new-tab shortcut.
        keyDown.flags = []
        keyUp.flags = []
        keyDown.postToPid(processID)
        keyUp.postToPid(processID)
        return true
    }

    private static func axElement(from value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    private static func axElements(from value: CFTypeRef?) -> [AXUIElement] {
        (value as? [AnyObject])?.compactMap(axElement) ?? []
    }
}
