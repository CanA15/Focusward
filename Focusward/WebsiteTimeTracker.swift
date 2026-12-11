import AppKit
import CoreGraphics
import IOKit.pwr_mgt

/// Turns regular samples of the front tab into time on websites. Each sample credits the website seen at the
/// previous sample, up to a short cap, so a missed sample, a slow browser, or sleep never adds time nobody spent.
struct WebsiteTimeTracker: Equatable {
    static let maxCreditPerSample: TimeInterval = 5
    /// Coming back to a website within this gap continues the same visit.
    static let visitGap: TimeInterval = 60

    struct Credit: Equatable {
        let domain: String
        let start: Date
        let end: Date
    }

    struct Update: Equatable {
        var credit: Credit?
        /// The website a new visit starts on.
        var visitStart: String?
    }

    private var lastDomain: String?
    private var lastSampleDate: Date?
    private var lastSeen: [String: Date] = [:]

    /// Records that `domain` is on screen at `date`, or that no listed website is (nil).
    mutating func observe(_ domain: String?, at date: Date) -> Update {
        var update = Update()
        if let lastDomain, let lastSampleDate, date > lastSampleDate {
            let end = min(date, lastSampleDate.addingTimeInterval(Self.maxCreditPerSample))
            update.credit = Credit(domain: lastDomain, start: lastSampleDate, end: end)
            lastSeen[lastDomain] = end
        }

        if let domain {
            let gap = lastSeen[domain].map { date.timeIntervalSince($0) }
            if domain != lastDomain {
                if gap.map({ $0 < 0 || $0 > Self.visitGap }) ?? true {
                    update.visitStart = domain
                }
            } else if let gap, gap > Self.visitGap {
                update.visitStart = domain
            }
        }

        if let domain { lastSeen[domain] = date }
        lastSeen = lastSeen.filter {
            let delta = date.timeIntervalSince($0.value)
            return delta >= 0 && delta <= Self.visitGap
        }
        lastDomain = domain
        lastSampleDate = date
        return update
    }

    /// Stops counting, for example before the Mac sleeps.
    mutating func reset() {
        self = WebsiteTimeTracker()
    }
}

/// What the Mac is doing right now, for counting time on websites. Tests pass fixed answers.
struct UsageProbe: Sendable {
    /// Without keyboard or pointer input for this long, time counts only while a video keeps the display awake.
    static let idleThreshold: TimeInterval = 120

    var frontmostBrowser: @MainActor @Sendable () -> SupportedBrowser?
    var isUserActive: @MainActor @Sendable () -> Bool

    static var system: UsageProbe {
        UsageProbe(
            frontmostBrowser: {
                guard let identifier = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return nil }
                return SupportedBrowser.allCases.first { $0.bundleIdentifier == identifier }
            },
            isUserActive: { isSomeoneUsingTheMac() }
        )
    }

    private static func isSomeoneUsingTheMac() -> Bool {
        if let session = CGSessionCopyCurrentDictionary() as? [String: Any] {
            if session["CGSSessionScreenIsLocked"] as? Bool == true {
                return false
            }
            if session[kCGSessionOnConsoleKey as String] as? Bool == false {
                return false
            }
        }
        if CGDisplayIsAsleep(CGMainDisplayID()) != 0 {
            return false
        }
        if let anyInput = CGEventType(rawValue: UInt32.max) {
            let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
            if idle >= 0 && idle < idleThreshold {
                return true
            }
        }
        return isDisplayKeptAwake()
    }

    // Browsers hold one of these while a video plays, so watching without touching the Mac still counts.
    private static func isDisplayKeptAwake() -> Bool {
        var status: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&status) == kIOReturnSuccess,
            let assertions = status?.takeRetainedValue() as? [String: Int]
        else {
            return false
        }
        return (assertions["PreventUserIdleDisplaySleep"] ?? 0) > 0
            || (assertions["NoDisplaySleepAssertion"] ?? 0) > 0
    }
}
