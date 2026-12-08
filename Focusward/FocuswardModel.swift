import AppKit
import Foundation
import Observation

enum DailyBreakError: LocalizedError {
    case blockedBySession(domain: String)
    case unavailable(domain: String)

    var errorDescription: String? {
        switch self {
        case .blockedBySession(let domain):
            "\(domain) is blocked by your current Block Session."
        case .unavailable(let domain):
            "Couldn't start a break for \(domain). Check the time left today."
        }
    }
}

@MainActor
@Observable
final class FocuswardModel {
    static let shared = FocuswardModel()

    private(set) var sessionSites: [SessionSite]
    private(set) var durationOption: DurationOption
    private(set) var customDurationMinutes: Int
    private(set) var unlockFrictionDelay: UnlockFrictionDelay
    private(set) var sessionStart: Date?
    private(set) var sessionEnd: Date?
    private(set) var sessionPauses: [DateInterval] = []
    private(set) var sessionSleepStart: Date?
    private(set) var lastCompletedSessionMinutes: Int?
    private(set) var automationMessage = "Ready"
    private(set) var redirectedTabCount = 0
    private(set) var dailyLimits: DailyLimits
    private(set) var dailyLimitsMessage = "Inactive"
    private(set) var dailyRedirectedTabCount = 0
    private(set) var statistics: FocusStatistics
    private(set) var statisticsClockFormat: StatisticsClockFormat

    struct RedirectTabKey: Hashable {
        let browser: SupportedBrowser
        let target: BrowserTabTarget
    }

    struct RecentRedirect {
        let domain: String
        let lastSeenAt: Date
    }

    static let redirectDeduplicationWindow: TimeInterval = 3

    private let store: SessionStore
    let browserAutomation: any BrowserTabAutomation
    let monitorsBrowsersAutomatically: Bool
    let now: () -> Date
    let calendar: Calendar
    @ObservationIgnored var monitorTask: Task<Void, Never>?
    @ObservationIgnored var sessionExpiryTask: Task<Void, Never>?
    @ObservationIgnored var recentRedirects: [RedirectTabKey: RecentRedirect] = [:]
    @ObservationIgnored nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []

    // Tests turn off the automatic monitor and pass controlled dates.
    init(
        store: SessionStore = SessionStore(),
        browserAutomation: any BrowserTabAutomation = BrowserAutomation(),
        monitorsBrowsersAutomatically: Bool = true,
        now: @escaping () -> Date = { Date() },
        calendar: Calendar = .current
    ) {
        let currentDate = now()
        self.store = store
        self.browserAutomation = browserAutomation
        self.monitorsBrowsersAutomatically = monitorsBrowsersAutomatically
        self.now = now
        self.calendar = calendar
        self.sessionSites = store.sessionSites
        self.unlockFrictionDelay = store.unlockFrictionDelay
        self.statisticsClockFormat = store.statisticsClockFormat
        self.statistics = (try? store.loadStatistics()) ?? FocusStatistics()

        let preferredDuration = store.preferredDurationMinutes
        if FocusDuration.presets.contains(preferredDuration) {
            durationOption = .preset(preferredDuration)
            customDurationMinutes = 240
        } else {
            durationOption = .custom
            customDurationMinutes = min(max(preferredDuration, 0), FocusDuration.maximumMinutes)
        }

        do {
            dailyLimits = try store.loadDailyLimits() ?? DailyLimits(now: currentDate)
            if dailyLimits.isActive {
                dailyLimitsMessage = "Browser monitoring active"
            }
        } catch {
            dailyLimits = DailyLimits(now: currentDate)
            dailyLimitsMessage = "Couldn't read saved Daily Limits. A backup was kept."
        }

        reconcileRestoredState(at: currentDate)
        refreshDailyLimits(at: currentDate)
        updateMonitor()
        if monitorsBrowsersAutomatically {
            observeSystemSleep()
        }
    }

    deinit {
        for observer in workspaceObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    var domains: [String] { sessionSites.filter(\.isBlocked).map(\.domain) }
    var isSessionActive: Bool { isSessionActive(at: now()) }
    var usesCustomDuration: Bool { durationOption == .custom }
    var canStartSession: Bool { !domains.isEmpty && selectedDurationMinutes > 0 }
    var isProtectionActive: Bool { isSessionActive || dailyLimits.isActive }
    var canActivateDailyLimits: Bool { !dailyLimits.enabledSites.isEmpty }

    var selectedDurationMinutes: Int {
        switch durationOption {
        case .preset(let minutes): minutes
        case .custom: customDurationMinutes
        }
    }

    func sessionSecondsLeft(at date: Date) -> Int {
        guard let sessionEnd else { return 0 }
        let remaining = sessionEnd.timeIntervalSince(date)
        guard remaining.isFinite, remaining > 0 else { return 0 }
        return remaining < Double(Int.max) ? Int(remaining) : Int.max
    }

    func sessionProgress(at date: Date) -> Double? {
        guard let sessionStart, let sessionEnd else { return nil }
        let total = sessionEnd.timeIntervalSince(sessionStart)
        guard total > 0 else { return nil }
        return min(max(date.timeIntervalSince(sessionStart) / total, 0), 1)
    }

    func sessionFocusedSeconds(at date: Date) -> Int {
        guard let sessionStart else { return 0 }
        let clampedDate = sessionEnd.map { min(date, $0) } ?? date
        let seconds = FocusStatistics.awakeSeconds(
            from: sessionStart,
            to: clampedDate,
            excluding: effectiveSessionPauses(asOf: clampedDate)
        )
        return max(0, Int(seconds))
    }

    func overlappingSessionSite(for rawValue: String) -> SessionSite? {
        guard let normalized = DomainMatcher.normalizeRule(rawValue),
            !sessionSites.contains(where: { $0.domain == normalized })
        else {
            return nil
        }
        return sessionSites.first { DomainMatcher.rulesOverlap($0.domain, normalized) }
    }

    @discardableResult
    func addSessionSite(_ rawValue: String) -> Bool {
        guard let normalized = DomainMatcher.normalizeRule(rawValue) else { return false }

        if let index = sessionSites.firstIndex(where: { $0.domain == normalized }) {
            if !sessionSites[index].isBlocked {
                sessionSites[index].isBlocked = true
                store.sessionSites = sessionSites
            }
        } else {
            guard !sessionSites.contains(where: { DomainMatcher.rulesOverlap($0.domain, normalized) }) else {
                return false
            }
            sessionSites.append(SessionSite(domain: normalized, isBlocked: true))
            sessionSites.sort { $0.domain < $1.domain }
            store.sessionSites = sessionSites
        }

        if isSessionActive {
            endDailyBreaksBlockedBySession()
        }
        return true
    }

    func setSessionSiteBlocked(_ domain: String, isBlocked: Bool) {
        guard !isSessionActive,
            let index = sessionSites.firstIndex(where: { $0.domain == domain }),
            sessionSites[index].isBlocked != isBlocked
        else {
            return
        }
        sessionSites[index].isBlocked = isBlocked
        store.sessionSites = sessionSites
    }

    func removeDomain(_ domain: String) {
        guard !isSessionActive else { return }
        sessionSites.removeAll { $0.domain == domain }
        store.sessionSites = sessionSites
    }

    func selectDuration(_ option: DurationOption) {
        if case .preset(let minutes) = option, !FocusDuration.presets.contains(minutes) { return }
        durationOption = option
        persistPreferredDuration()
    }

    func setCustomDuration(hours: Int, minutes: Int) {
        customDurationMinutes = FocusDuration.totalMinutes(hours: hours, minutes: minutes)
        durationOption = .custom
        persistPreferredDuration()
    }

    func setUnlockFrictionDelay(_ delay: UnlockFrictionDelay) {
        guard !isProtectionActive else { return }
        unlockFrictionDelay = delay
        store.unlockFrictionDelay = delay
    }

    func startSession() {
        guard !isSessionActive, canStartSession else { return }

        let start = now()
        let end = start.addingTimeInterval(TimeInterval(selectedDurationMinutes * 60))
        sessionStart = start
        sessionEnd = end
        sessionPauses = []
        sessionSleepStart = nil
        lastCompletedSessionMinutes = nil
        redirectedTabCount = 0
        automationMessage = "Starting browser monitoring…"
        store.sessionStart = start
        store.sessionEnd = end
        store.sessionPauses = []
        store.sessionSleepStart = nil
        endDailyBreaksBlockedBySession()
        updateMonitor()
    }
}

// MARK: - Daily Limits, Statistics & Lifecycle

extension FocuswardModel {
    @discardableResult
    func addDailySite(_ rawValue: String, allowanceMinutes: Int = 30) -> Bool {
        guard !dailyLimits.isActive, let normalized = DomainMatcher.normalizeRule(rawValue) else { return false }
        if let existing = dailyLimits.overlappingSite(for: normalized) {
            dailyLimitsMessage =
                existing.domain == normalized
                ? "\(normalized) already has a daily limit."
                : "\(normalized) overlaps with \(existing.domain)."
            return false
        }

        guard dailyLimits.addSite(domain: normalized, allowanceMinutes: allowanceMinutes, at: now()) else {
            return false
        }

        dailyLimitsMessage = "Added \(normalized)"
        persistDailyLimits()
        return true
    }

    func stepDailyAllowance(for domain: String, deltaMinutes: Int) {
        refreshDailyLimits()
        guard let site = dailyLimits.site(for: domain),
            dailyLimits.updateAllowance(for: domain, minutes: site.allowanceMinutes + deltaMinutes)
        else {
            return
        }
        dailyLimitsMessage = "Updated \(domain)"
        persistDailyLimits()
    }

    func setDailySiteEnabled(_ enabled: Bool, for domain: String) {
        refreshDailyLimits()
        guard dailyLimits.setSiteEnabled(enabled, for: domain) else { return }
        dailyLimitsMessage = enabled ? "Enabled \(domain)" : "Paused \(domain)"
        persistDailyLimits()
    }

    func removeDailyLimit(for domain: String) {
        guard dailyLimits.removeSite(domain: domain) else { return }
        dailyLimitsMessage = "Removed \(domain)"
        persistDailyLimits()
    }

    func setDailyLimitsActive(_ active: Bool) {
        guard active != dailyLimits.isActive else { return }
        if active, !canActivateDailyLimits { return }

        let date = now()
        dailyLimits.setActive(active, at: date)
        dailyRedirectedTabCount = 0
        dailyLimitsMessage = active ? "Starting browser monitoring…" : "Inactive"
        persistDailyLimits()
        updateMonitor()
    }

    func canStartDailyBreak(for domain: String) -> Bool {
        guard dailyLimits.isActive,
            let site = dailyLimits.site(for: domain),
            site.isEnabled,
            site.activeBreak == nil,
            site.remainingMinutes > 0
        else {
            return false
        }
        return !isBlockedBySession(domain)
    }

    func isBlockedBySession(_ domain: String, at date: Date? = nil) -> Bool {
        isSessionActive(at: date ?? now()) && domains.contains { DomainMatcher.rulesOverlap($0, domain) }
    }

    func startDailyBreak(for domain: String, minutes: Int) throws {
        guard !isBlockedBySession(domain) else {
            throw DailyBreakError.blockedBySession(domain: domain)
        }
        let date = now()
        guard dailyLimits.startBreak(for: domain, minutes: minutes, at: date) else {
            throw DailyBreakError.unavailable(domain: domain)
        }
        persistDailyLimits()
    }

    func endDailyBreak(for domain: String) {
        guard dailyLimits.endBreak(for: domain, at: now()) else { return }
        persistDailyLimits()
    }

    func refreshDailyLimits(at date: Date? = nil) {
        let previous = dailyLimits
        dailyLimits.refresh(at: date ?? now())
        if dailyLimits != previous {
            persistDailyLimits()
        }
    }

    func endSessionEarly() {
        guard isSessionActive else { return }
        finishSession(message: "Session ended early", completed: false, at: now())
    }

    func completeSessionIfExpired(at date: Date? = nil) {
        let checkDate = date ?? now()
        guard let end = sessionEnd, end <= checkDate else { return }
        finishSession(message: "Session complete", completed: true, at: end, pruningRelativeTo: checkDate)
    }

    func handleSystemSleep(at date: Date? = nil) {
        let sleepDate = date ?? now()
        guard let start = sessionStart, let end = sessionEnd, sleepDate < end else { return }
        guard sessionSleepStart == nil else { return }
        let clampedStart = max(sleepDate, start)
        sessionSleepStart = clampedStart
        store.sessionSleepStart = clampedStart
    }

    func handleSystemWake(at date: Date? = nil) {
        let wakeDate = date ?? now()
        closeSleepPause(upTo: sessionEnd.map { min(wakeDate, $0) } ?? wakeDate)
        completeSessionIfExpired(at: wakeDate)
        refreshDailyLimits(at: wakeDate)
    }

    func recordFrictionSave() {
        statistics.recordFrictionSave(at: now(), calendar: calendar)
        persistStatistics()
    }

    func setStatisticsClockFormat(_ format: StatisticsClockFormat) {
        statisticsClockFormat = format
        store.statisticsClockFormat = format
    }

    func statisticsSummary(
        for timeframe: StatisticsTimeframe,
        at date: Date? = nil,
        calendar: Calendar? = nil
    ) -> StatisticsSummary {
        let targetDate = date ?? now()
        let effectiveEnd = sessionEnd.map { min(targetDate, $0) } ?? targetDate
        return statistics.summary(
            for: timeframe,
            asOf: targetDate,
            activeSessionStart: sessionStart,
            activeSessionEnd: sessionEnd,
            activeSessionPauses: effectiveSessionPauses(asOf: effectiveEnd),
            clockFormat: statisticsClockFormat,
            calendar: calendar ?? self.calendar
        )
    }

    func recordBlockedAttempt(domain: String, at date: Date) {
        statistics.recordBlockedAttempt(domain: domain, at: date, calendar: calendar)
    }

    func applyMonitoringOutcome(
        sessionRedirects: Int,
        dailyRedirects: Int,
        errors: [String],
        didRecordBlockedAttempt: Bool
    ) {
        if didRecordBlockedAttempt {
            persistStatistics()
        }
        if sessionEnd != nil {
            redirectedTabCount += sessionRedirects
            automationMessage = monitoringMessage(errors: errors, redirects: sessionRedirects)
        }
        if dailyLimits.isActive {
            dailyRedirectedTabCount += dailyRedirects
            dailyLimitsMessage = monitoringMessage(errors: errors, redirects: dailyRedirects)
        }
    }

    private func reconcileRestoredState(at currentDate: Date) {
        sessionStart = store.sessionStart
        sessionEnd = store.sessionEnd
        sessionPauses = store.sessionPauses
        sessionSleepStart = store.sessionSleepStart

        guard let storedEnd = sessionEnd else {
            sessionStart = nil
            sessionPauses = []
            sessionSleepStart = nil
            store.clearSession()
            return
        }

        closeSleepPause(upTo: min(currentDate, storedEnd))
        if storedEnd <= currentDate {
            if let start = sessionStart, storedEnd > start {
                statistics.recordFocusSession(
                    from: start,
                    to: storedEnd,
                    completed: true,
                    excluding: sessionPauses,
                    pruningRelativeTo: currentDate,
                    calendar: calendar
                )
                persistStatistics()
            }
            sessionStart = nil
            sessionEnd = nil
            sessionPauses = []
            sessionSleepStart = nil
            store.clearSession()
        }
    }

    private func isSessionActive(at date: Date) -> Bool {
        sessionEnd.map { $0 > date } ?? false
    }

    private func monitoringMessage(errors: [String], redirects: Int) -> String {
        if let firstError = errors.first { return firstError }
        return redirects > 0
            ? "Blocked \(countText(redirects, singular: "browser tab"))"
            : "Browser monitoring active"
    }

    private func finishSession(
        message: String,
        completed: Bool,
        at date: Date,
        pruningRelativeTo referenceDate: Date? = nil
    ) {
        let effectiveEnd = sessionEnd.map { min(date, $0) } ?? date
        let pruneReference = referenceDate ?? effectiveEnd
        let pauses = effectiveSessionPauses(asOf: effectiveEnd)
        if let start = sessionStart, effectiveEnd > start {
            let awakeSeconds = FocusStatistics.awakeSeconds(from: start, to: effectiveEnd, excluding: pauses)
            lastCompletedSessionMinutes =
                completed && awakeSeconds > 0
                ? max(1, Int((awakeSeconds / 60).rounded()))
                : nil
            statistics.recordFocusSession(
                from: start,
                to: effectiveEnd,
                completed: completed,
                excluding: pauses,
                pruningRelativeTo: pruneReference,
                calendar: calendar
            )
            persistStatistics()
        } else {
            lastCompletedSessionMinutes = nil
        }
        sessionStart = nil
        sessionEnd = nil
        sessionPauses = []
        sessionSleepStart = nil
        store.clearSession()
        automationMessage = message
        updateMonitor()
    }

    private func closeSleepPause(upTo endDate: Date) {
        guard let sleepStart = sessionSleepStart else { return }
        if endDate > sleepStart {
            sessionPauses.append(DateInterval(start: sleepStart, end: endDate))
            store.sessionPauses = sessionPauses
            sessionPauses = store.sessionPauses
        }
        sessionSleepStart = nil
        store.sessionSleepStart = nil
    }

    private func effectiveSessionPauses(asOf date: Date) -> [DateInterval] {
        guard let sleepStart = sessionSleepStart, date > sleepStart else { return sessionPauses }
        return sessionPauses + [DateInterval(start: sleepStart, end: date)]
    }

    private func observeSystemSleep() {
        let center = NSWorkspace.shared.notificationCenter
        let willSleep = center.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleSystemSleep() }
        }
        let didWake = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleSystemWake() }
        }
        workspaceObservers = [willSleep, didWake]
    }

    private func endDailyBreaksBlockedBySession() {
        let previous = dailyLimits
        dailyLimits.endBreaks(overlapping: domains, at: now())
        if dailyLimits != previous { persistDailyLimits() }
    }

    private func persistPreferredDuration() {
        if selectedDurationMinutes > 0 { store.preferredDurationMinutes = selectedDurationMinutes }
    }

    private func persistDailyLimits() {
        do {
            try store.saveDailyLimits(dailyLimits)
        } catch {
            dailyLimitsMessage = "Couldn't save Daily Limits. \(error.localizedDescription)"
        }
    }

    private func persistStatistics() {
        try? store.saveStatistics(statistics)
    }
}
