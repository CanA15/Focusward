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
    static let shared = makeShared()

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
    private(set) var monitoringError: String?
    private(set) var redirectedTabCount = 0
    private(set) var dailyLimits: DailyLimits
    private(set) var dailyLimitsMessage = "Inactive"
    private(set) var dailyLimitsError: String?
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
    /// Time on websites is saved at least this often, and whenever a visit starts.
    static let websiteTimeSaveInterval: TimeInterval = 30

    private let store: SessionStore
    let browserAutomation: any BrowserTabAutomation
    let usage: UsageProbe
    private(set) var monitorsBrowsersAutomatically: Bool
    let now: () -> Date
    let calendar: Calendar
    @ObservationIgnored var monitorTask: Task<Void, Never>?
    @ObservationIgnored var sessionExpiryTask: Task<Void, Never>?
    @ObservationIgnored var recentRedirects: [RedirectTabKey: RecentRedirect] = [:]
    @ObservationIgnored var websiteTracker = WebsiteTimeTracker()
    @ObservationIgnored private(set) var isSystemAsleep = false
    @ObservationIgnored private(set) var websiteTrackingGeneration = 0
    @ObservationIgnored private var unsavedWebsiteSeconds: TimeInterval = 0
    @ObservationIgnored private var isDailyLimitsAddError = false
    @ObservationIgnored nonisolated(unsafe) private var workspaceObservers: [NSObjectProtocol] = []

    private static func makeShared() -> FocuswardModel {
        if AppRuntime.isRunningTestsOrPreviews || AppRuntime.existingOtherInstance != nil {
            return FocuswardModel(
                store: SessionStore(defaults: AppRuntime.makeEphemeralDefaults()),
                monitorsBrowsersAutomatically: false
            )
        }
        // AppDelegate enables browser monitoring in applicationDidFinishLaunching after confirming single instance.
        return FocuswardModel(monitorsBrowsersAutomatically: false)
    }

    // Tests turn off the automatic monitor and pass controlled dates.
    init(
        store: SessionStore = SessionStore(),
        browserAutomation: any BrowserTabAutomation = BrowserAutomation(),
        usage: UsageProbe = .system,
        monitorsBrowsersAutomatically: Bool = true,
        now: @escaping () -> Date = { Date() },
        calendar: Calendar = .autoupdatingCurrent
    ) {
        let currentDate = now()
        self.store = store
        self.browserAutomation = browserAutomation
        self.usage = usage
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
            dailyLimits = try store.loadDailyLimits() ?? DailyLimits(now: currentDate, calendar: calendar)
            if dailyLimits.isActive {
                dailyLimitsMessage = "Browser monitoring active"
            }
        } catch {
            dailyLimits = DailyLimits(now: currentDate, calendar: calendar)
            let message = "Couldn't read saved Daily Limits. A backup was kept."
            dailyLimitsMessage = message
            dailyLimitsError = message
            isDailyLimitsAddError = false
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

    func startAutomaticMonitoring() {
        guard !monitorsBrowsersAutomatically else { return }
        monitorsBrowsersAutomatically = true
        observeSystemSleep()
        updateMonitor()
    }

    var domains: [String] { sessionSites.filter(\.isBlocked).map(\.domain) }
    var isSessionActive: Bool { isSessionActive(at: now()) }
    var usesCustomDuration: Bool { durationOption == .custom }
    var canStartSession: Bool { !domains.isEmpty && selectedDurationMinutes > 0 }
    var isProtectionActive: Bool { isSessionActive || dailyLimits.isActive }
    var canActivateDailyLimits: Bool { !dailyLimits.enabledSites.isEmpty }
    /// Every website in the Block Session and Daily Limits lists, checked or not. Only these count toward Statistics.
    var trackedWebsites: [String] {
        Array(Set(sessionSites.map(\.domain)).union(dailyLimits.sites.map(\.domain))).sorted()
    }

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
        updateMonitor()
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
        updateMonitor()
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
        updateMonitor(restartImmediately: true)
    }
}

// MARK: - Daily Limits, Statistics & Lifecycle

extension FocuswardModel {
    @discardableResult
    func addDailySite(_ rawValue: String, allowanceMinutes: Int = 30) -> Bool {
        guard !dailyLimits.isActive, let normalized = DomainMatcher.normalizeRule(rawValue) else { return false }
        if let existing = dailyLimits.overlappingSite(for: normalized) {
            let message =
                existing.domain == normalized
                ? "\(normalized) already has a daily limit."
                : "\(normalized) overlaps with \(existing.domain)."
            dailyLimitsMessage = message
            dailyLimitsError = message
            isDailyLimitsAddError = true
            return false
        }

        guard dailyLimits.addSite(domain: normalized, allowanceMinutes: allowanceMinutes, at: now(), calendar: calendar)
        else {
            return false
        }

        dailyLimitsMessage = "Added \(normalized)"
        dailyLimitsError = nil
        isDailyLimitsAddError = false
        persistDailyLimits()
        updateMonitor()
        return true
    }

    func clearDailyLimitsAddError() {
        guard isDailyLimitsAddError else { return }
        dailyLimitsError = nil
        isDailyLimitsAddError = false
    }

    func stepDailyAllowance(for domain: String, deltaMinutes: Int) {
        refreshDailyLimits()
        guard let site = dailyLimits.site(for: domain),
            dailyLimits.updateAllowance(for: domain, minutes: site.allowanceMinutes + deltaMinutes)
        else {
            return
        }
        dailyLimitsMessage = "Updated \(domain)"
        dailyLimitsError = nil
        isDailyLimitsAddError = false
        persistDailyLimits()
    }

    func setDailySiteEnabled(_ enabled: Bool, for domain: String) {
        refreshDailyLimits()
        guard dailyLimits.setSiteEnabled(enabled, for: domain) else { return }
        dailyLimitsMessage = enabled ? "Enabled \(domain)" : "Paused \(domain)"
        dailyLimitsError = nil
        isDailyLimitsAddError = false
        persistDailyLimits()
    }

    func removeDailyLimit(for domain: String) {
        guard dailyLimits.removeSite(domain: domain) else { return }
        dailyLimitsMessage = "Removed \(domain)"
        dailyLimitsError = nil
        isDailyLimitsAddError = false
        persistDailyLimits()
        updateMonitor()
    }

    func setDailyLimitsActive(_ active: Bool) {
        guard active != dailyLimits.isActive else { return }
        if active, !canActivateDailyLimits { return }

        let date = now()
        dailyLimits.setActive(active, at: date, calendar: calendar)
        dailyRedirectedTabCount = 0
        dailyLimitsMessage = active ? "Starting browser monitoring…" : "Inactive"
        dailyLimitsError = nil
        isDailyLimitsAddError = false
        persistDailyLimits()
        updateMonitor(restartImmediately: active)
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
        guard dailyLimits.startBreak(for: domain, minutes: minutes, at: date, calendar: calendar) else {
            throw DailyBreakError.unavailable(domain: domain)
        }
        persistDailyLimits()
    }

    func endDailyBreak(for domain: String) {
        guard dailyLimits.endBreak(for: domain, at: now(), calendar: calendar) else { return }
        persistDailyLimits()
    }

    func refreshDailyLimits(at date: Date? = nil) {
        let previous = dailyLimits
        dailyLimits.refresh(at: date ?? now(), calendar: calendar)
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
        finishSession(message: "Session complete", completed: true, at: end)
    }

    func handleSystemSleep(at date: Date? = nil) {
        isSystemAsleep = true
        stopCountingWebsiteTime()
        let sleepDate = date ?? now()
        guard let start = sessionStart, let end = sessionEnd, sleepDate < end else { return }
        guard sessionSleepStart == nil else { return }
        let clampedStart = max(sleepDate, start)
        sessionSleepStart = clampedStart
        store.sessionSleepStart = clampedStart
    }

    func handleSystemWake(at date: Date? = nil) {
        isSystemAsleep = false
        let wakeDate = date ?? now()
        closeSleepPause(upTo: sessionEnd.map { min(wakeDate, $0) } ?? wakeDate)
        completeSessionIfExpired(at: wakeDate)
        refreshDailyLimits(at: wakeDate)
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
        statistics.summary(
            for: timeframe,
            asOf: date ?? now(),
            clockFormat: statisticsClockFormat,
            calendar: calendar ?? self.calendar
        )
    }

    func recordBlockedAttempt(domain: String, at date: Date) {
        statistics.recordBlockedAttempt(domain: domain, at: date, calendar: calendar)
    }

    func recordWebsiteTime(_ update: WebsiteTimeTracker.Update, at date: Date) {
        var recordedVisit = false
        if let credit = update.credit {
            statistics.recordWebsiteTime(domain: credit.domain, from: credit.start, to: credit.end, calendar: calendar)
            unsavedWebsiteSeconds += credit.end.timeIntervalSince(credit.start)
            if let normalized = DomainMatcher.normalizeRule(credit.domain) {
                // A continuous stay across midnight shouldn't show time with 0 visits on the new day.
                for dayDate in creditedDayDates(for: credit) {
                    let key = FocusStatistics.dayKey(for: dayDate, calendar: calendar)
                    if (statistics.dailyRecords[key]?.websiteVisits[normalized] ?? 0) == 0 {
                        statistics.recordWebsiteVisit(domain: normalized, at: dayDate, calendar: calendar)
                        recordedVisit = true
                    }
                }
            }
        }
        if let domain = update.visitStart {
            statistics.recordWebsiteVisit(domain: domain, at: date, calendar: calendar)
            recordedVisit = true
        }
        if recordedVisit || unsavedWebsiteSeconds >= Self.websiteTimeSaveInterval {
            persistStatistics()
        }
    }

    /// Ends the current stretch on a website, for sleep, quitting, or when nothing is listed any more.
    func stopCountingWebsiteTime() {
        websiteTrackingGeneration &+= 1
        websiteTracker.reset()
        if unsavedWebsiteSeconds > 0 { persistStatistics() }
    }

    private func creditedDayDates(for credit: WebsiteTimeTracker.Credit) -> [Date] {
        guard credit.end > credit.start else { return [] }
        let startDay = calendar.startOfDay(for: credit.start)
        let endDay = calendar.startOfDay(for: credit.end)
        if endDay > startDay && credit.end > endDay {
            return [credit.start, credit.end]
        }
        return [credit.start]
    }

    func clearMonitoringError() {
        monitoringError = nil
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
        monitoringError = (sessionEnd != nil || dailyLimits.isActive) ? errors.first : nil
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

    private func finishSession(message: String, completed: Bool, at date: Date) {
        let effectiveEnd = sessionEnd.map { min(date, $0) } ?? date
        let pauses = effectiveSessionPauses(asOf: effectiveEnd)
        if let start = sessionStart, effectiveEnd > start {
            let awakeSeconds = FocusStatistics.awakeSeconds(from: start, to: effectiveEnd, excluding: pauses)
            lastCompletedSessionMinutes =
                completed && awakeSeconds > 0
                ? max(1, Int((awakeSeconds / 60).rounded()))
                : nil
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
        dailyLimits.endBreaks(overlapping: domains, at: now(), calendar: calendar)
        if dailyLimits != previous { persistDailyLimits() }
    }

    private func persistPreferredDuration() {
        if selectedDurationMinutes > 0 { store.preferredDurationMinutes = selectedDurationMinutes }
    }

    private func persistDailyLimits() {
        do {
            try store.saveDailyLimits(dailyLimits)
        } catch {
            let message = "Couldn't save Daily Limits. \(error.localizedDescription)"
            dailyLimitsMessage = message
            dailyLimitsError = message
            isDailyLimitsAddError = false
        }
    }

    private func persistStatistics() {
        try? store.saveStatistics(statistics)
        unsavedWebsiteSeconds = 0
    }
}
