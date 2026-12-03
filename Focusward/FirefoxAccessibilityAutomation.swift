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
    private static let maxTraversalDepth = 16
    private static let maxVisitedElements = 600

    private let queue = DispatchSerialQueue(label: "app.focusward.local.firefox-automation")
    private var hasPromptedForAccessibility = false
    private var enhancedAccessibilityPID: pid_t?

    nonisolated var unownedExecutor: UnownedSerialExecutor {
        queue.asUnownedSerialExecutor()
    }

    func tabs() throws -> [BrowserTabSnapshot] {
        guard let application = runningFirefox() else { return [] }
        guard ensureAccessibilityTrusted() else {
            throw BrowserAutomationError.execution(
                browser: .firefox,
                message: "Permission is required. Allow Focusward to control Firefox in Privacy & Security → Accessibility."
            )
        }

        let pid = application.processIdentifier
        let appElement = AXUIElementCreateApplication(pid)
        let windows = Self.axWindows(of: appElement)
        guard !windows.isEmpty else { return [] }

        var snapshots: [BrowserTabSnapshot] = []
        var sawBrowserStructure = false

        for (offset, window) in windows.enumerated() {
            let inspection = Self.inspectWindow(window)
            if inspection.hasWebArea || inspection.addressBar != nil {
                sawBrowserStructure = true
            }
            if let url = inspection.url {
                snapshots.append(
                    BrowserTabSnapshot(
                        browser: .firefox,
                        target: .firefoxWindow(processID: pid, windowIndex: offset + 1),
                        url: url
                    )
                )
            }
        }

        // Firefox builds its full macOS accessibility tree lazily. Enable it once per process if needed.
        if !sawBrowserStructure, enhancedAccessibilityPID != pid {
            AXUIElementSetAttributeValue(appElement, Self.manualAccessibilityAttribute as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(appElement, Self.enhancedUserInterfaceAttribute as CFString, kCFBooleanTrue)
            enhancedAccessibilityPID = pid
        }

        return snapshots
    }

    func redirect(_ tab: BrowserTabSnapshot, to destination: URL) -> Bool {
        guard tab.browser == .firefox, case .firefoxWindow(let processID, let windowIndex) = tab.target else {
            return false
        }
        guard AXIsProcessTrusted() else { return false }
        guard let application = runningFirefox(), application.processIdentifier == processID else {
            return false
        }

        let appElement = AXUIElementCreateApplication(processID)
        let windows = Self.axWindows(of: appElement)
        guard windowIndex >= 1, windowIndex <= windows.count else { return false }

        let window = windows[windowIndex - 1]
        let inspection = Self.inspectWindow(window)
        guard inspection.url == tab.url, let addressBar = inspection.addressBar else {
            return false
        }

        let mainStatus = AXUIElementSetAttributeValue(window, kAXMainAttribute as CFString, kCFBooleanTrue)
        let focusStatus = AXUIElementSetAttributeValue(addressBar, kAXFocusedAttribute as CFString, kCFBooleanTrue)
        let setStatus = AXUIElementSetAttributeValue(
            addressBar,
            kAXValueAttribute as CFString,
            destination.absoluteString as CFTypeRef
        )
        guard setStatus == .success else { return false }

        if Self.supportsAction(kAXConfirmAction, on: addressBar),
           AXUIElementPerformAction(addressBar, kAXConfirmAction as CFString) == .success
        {
            return true
        }

        // Verify the window and address bar still hold focus and the shield URL before posting Return.
        let isWindowMain = mainStatus == .success || Self.boolAttribute(kAXMainAttribute as CFString, of: window)
        let isAddressBarFocused = focusStatus == .success
            && Self.boolAttribute(kAXFocusedAttribute as CFString, of: addressBar)
        let currentValue = Self.stringAttribute(kAXValueAttribute as CFString, of: addressBar)
        guard Self.canSubmitWithReturnKey(
            isWindowMain: isWindowMain,
            isAddressBarFocused: isAddressBarFocused,
            addressBarValue: currentValue,
            expectedDestination: destination.absoluteString
        ) else {
            return false
        }

        return Self.postReturnKey(to: processID)
    }

    static func normalizeCandidateURL(_ rawValue: String) -> String? {
        let trimmed = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            return nil
        }

        if trimmed.contains("://") {
            guard
                let url = URL(string: trimmed),
                let scheme = url.scheme?.lowercased(),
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
        if ignoredPrefixes.contains(where: { lowercased.hasPrefix($0) }) {
            return nil
        }

        let candidate = "https://\(trimmed)"
        guard let host = DomainMatcher.hostname(from: candidate), host.contains(".") else {
            return nil
        }
        return candidate
    }

    static func selectTabURL(
        webAreaURL: String?,
        addressBarValue: String?,
        isAddressBarFocused: Bool
    ) -> String? {
        if let webAreaURL, let normalized = normalizeCandidateURL(webAreaURL) {
            return normalized
        }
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
        guard role == kAXTextFieldRole || role == kAXComboBoxRole else { return 0 }
        guard isValueSettable else { return 0 }

        if domIdentifier == "urlbar-input" {
            return role == kAXTextFieldRole ? 100 : 90
        }

        if let domIdentifier, domIdentifier.lowercased().contains("search") {
            return 0
        }

        guard isInsideToolbar else { return 0 }
        guard value.flatMap(normalizeCandidateURL) != nil else { return 0 }

        return role == kAXTextFieldRole ? 70 : 60
    }

    static func canUseAddressBarCandidate(
        priority: Int,
        candidateValue: String?,
        webAreaURL: String?
    ) -> Bool {
        guard priority > 0 else { return false }
        if priority >= 90 {
            return true
        }
        guard let webAreaURL,
              let normalizedWebAreaURL = normalizeCandidateURL(webAreaURL),
              let webAreaHost = DomainMatcher.hostname(from: normalizedWebAreaURL)
        else {
            return true
        }
        guard let candidateValue,
              let normalizedCandidate = normalizeCandidateURL(candidateValue),
              let candidateHost = DomainMatcher.hostname(from: normalizedCandidate)
        else {
            return false
        }
        let normalizeHost: (String) -> String = { host in
            host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return normalizeHost(candidateHost) == normalizeHost(webAreaHost)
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

    private func runningFirefox() -> NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: SupportedBrowser.firefox.bundleIdentifier)
            .first { !$0.isTerminated }
    }

    private func ensureAccessibilityTrusted() -> Bool {
        if AXIsProcessTrusted() {
            hasPromptedForAccessibility = false
            return true
        }
        if !hasPromptedForAccessibility {
            hasPromptedForAccessibility = true
            let options = [Self.trustedCheckOptionPromptKey: true] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return false
    }

    private static func inspectWindow(_ window: AXUIElement) -> WindowInspection {
        var queue: [(element: AXUIElement, depth: Int, isInsideToolbar: Bool)] = [(window, 0, false)]
        var head = 0
        var visited = 0

        var webAreaURL: String?
        var hasWebArea = false
        var bestAddressBar: (element: AXUIElement, priority: Int, value: String?, isFocused: Bool)?

        while head < queue.count, visited < maxVisitedElements {
            let current = queue[head]
            head += 1
            visited += 1

            let role = stringAttribute(kAXRoleAttribute as CFString, of: current.element)
            if role == webAreaRole {
                hasWebArea = true
                if webAreaURL == nil, let url = urlAttribute(kAXURLAttribute as CFString, of: current.element) {
                    webAreaURL = url
                }
                // Never traverse inside web page content.
                continue
            }

            let isInsideToolbar = current.isInsideToolbar || role == kAXToolbarRole
            if let role, role == kAXTextFieldRole || role == kAXComboBoxRole {
                let domIdentifier = stringAttribute(domIdentifierAttribute as CFString, of: current.element)
                if (domIdentifier == "urlbar-input" || isInsideToolbar),
                   isAttributeSettable(kAXValueAttribute as CFString, of: current.element)
                {
                    let value = stringAttribute(kAXValueAttribute as CFString, of: current.element)
                    let priority = addressBarPriority(
                        role: role,
                        domIdentifier: domIdentifier,
                        isInsideToolbar: isInsideToolbar,
                        isValueSettable: true,
                        value: value
                    )
                    if priority > (bestAddressBar?.priority ?? 0) {
                        let isFocused = boolAttribute(kAXFocusedAttribute as CFString, of: current.element)
                        bestAddressBar = (current.element, priority, value, isFocused)
                    }
                }
            }

            guard current.depth < maxTraversalDepth else { continue }
            for child in axElements(from: copyAttribute(kAXChildrenAttribute as CFString, of: current.element)) {
                queue.append((child, current.depth + 1, isInsideToolbar))
            }
        }

        let validatedAddressBar: (element: AXUIElement, priority: Int, value: String?, isFocused: Bool)?
        if let candidate = bestAddressBar,
           canUseAddressBarCandidate(
               priority: candidate.priority,
               candidateValue: candidate.value,
               webAreaURL: webAreaURL
           )
        {
            validatedAddressBar = candidate
        } else {
            validatedAddressBar = nil
        }

        let selectedURL = selectTabURL(
            webAreaURL: webAreaURL,
            addressBarValue: validatedAddressBar?.value,
            isAddressBarFocused: validatedAddressBar?.isFocused ?? false
        )
        return WindowInspection(url: selectedURL, addressBar: validatedAddressBar?.element, hasWebArea: hasWebArea)
    }

    private static func axWindows(of appElement: AXUIElement) -> [AXUIElement] {
        let windows = axElements(from: copyAttribute(kAXWindowsAttribute as CFString, of: appElement))
        if !windows.isEmpty {
            return windows
        }
        if let focusedWindow = axElement(from: copyAttribute(kAXFocusedWindowAttribute as CFString, of: appElement)) {
            return [focusedWindow]
        }
        return []
    }

    private static func copyAttribute(_ attribute: CFString, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value
    }

    private static func stringAttribute(_ attribute: CFString, of element: AXUIElement) -> String? {
        copyAttribute(attribute, of: element) as? String
    }

    private static func urlAttribute(_ attribute: CFString, of element: AXUIElement) -> String? {
        guard let value = copyAttribute(attribute, of: element) else { return nil }
        if let url = value as? URL {
            return url.absoluteString
        }
        return value as? String
    }

    private static func boolAttribute(_ attribute: CFString, of element: AXUIElement) -> Bool {
        (copyAttribute(attribute, of: element) as? NSNumber)?.boolValue ?? false
    }

    private static func isAttributeSettable(_ attribute: CFString, of element: AXUIElement) -> Bool {
        var settable = DarwinBoolean(false)
        guard AXUIElementIsAttributeSettable(element, attribute, &settable) == .success else {
            return false
        }
        return settable.boolValue
    }

    private static func supportsAction(_ action: String, on element: AXUIElement) -> Bool {
        var actions: CFArray?
        guard AXUIElementCopyActionNames(element, &actions) == .success, let names = actions as? [String] else {
            return false
        }
        return names.contains(action)
    }

    private static func postReturnKey(to processID: pid_t) -> Bool {
        guard
            let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_Return), keyDown: true),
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
        guard let array = value as? [AnyObject] else { return [] }
        return array.compactMap { axElement(from: $0) }
    }
}
