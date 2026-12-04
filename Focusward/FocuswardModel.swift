import Foundation
import Observation

enum DailyBreakError: LocalizedError {
    case blockedBySession(domain: String)
    case unavailable(domain: String)

    var errorDescription: String? {
        switch self {
        case .blockedBySession(let domain):
            "The focus session blocks \(domain)."
        case .unavailable(let domain):
            "The break for \(domain) cannot start. Check the break time left today."
        }
    }
}

private struct ShieldPageError: LocalizedError {
    var errorDescription: String? {
        "Focusward could not open the bundled shield page."
    }
}

@MainActor
@Observable
final class FocuswardModel {
    static let shared = FocuswardModel()

    private(set) var sessionSites: [SessionSite]
    var draftDomain = ""
    private(set) var durationOption: DurationOption
    private(set) var customDurationMinutes: Int
    private(set) var unlockFrictionDelay: UnlockFrictionDelay
    private(set) var sessionStart: Date?
    private(set) var sessionEnd: Date?
    private(set) var automationMessage = "Ready"
    private(set) var redirectedTabCount = 0
    private(set) var dailyLimits: DailyLimits
    var dailyDraftDomain = ""
    private(set) var dailyDraftAllowanceMinutes = 30
    private(set) var dailyLimitsMessage: String
    private(set) var dailyRedirectedTabCount = 0
    private(set) var statistics: FocusStatistics
    private(set) var statisticsClockFormat: StatisticsClockFormat

    private let store: SessionStore
    private let browserAutomation: any BrowserTabAutomation
    private let monitorsBrowsersAutomatically: Bool
    private let now: () -> Date
    @ObservationIgnored private var monitorTask: Task<Void, Never>?
    @ObservationIgnored private var sessionExpiryTask: Task<Void, Never>?

    // Tests turn off the automatic monitor and pass controlled dates.
    init(
        store: SessionStore = SessionStore(),
        browserAutomation: any BrowserTabAutomation = BrowserAutomation(),
        monitorsBrowsersAutomatically: Bool = true,
        now: @escaping () -> Date = { Date() }
    ) {
        let currentDate = now()
        var restoredDailyLimits = DailyLimits(now: currentDate)
        var initialDailyLimitsMessage = "Inactive"
        do {
            restoredDailyLimits = try store.loadDailyLimits() ?? restoredDailyLimits
        } catch {
            initialDailyLimitsMessage = "Focusward could not read the saved Daily Limits. It kept a copy of the data."
        }
        if restoredDailyLimits.isActive {
            initialDailyLimitsMessage = "Browser monitoring active"
        }

        let preferredDuration = store.preferredDurationMinutes
        let initialDurationOption: DurationOption
        let initialCustomDurationMinutes: Int
        if FocusDuration.presets.contains(preferredDuration) {
            initialDurationOption = .preset(preferredDuration)
            initialCustomDurationMinutes = 240
        } else {
            initialDurationOption = .custom
            initialCustomDurationMinutes = min(max(preferredDuration, 0), FocusDuration.maximumMinutes)
        }

        var restoredStatistics = (try? store.loadStatistics()) ?? FocusStatistics()
        var statisticsChanged = false

        let initialSessionStart: Date?
        let initialSessionEnd: Date?
        if let storedEnd = store.sessionEnd, storedEnd > currentDate {
            initialSessionStart = store.sessionStart
            initialSessionEnd = storedEnd
        } else {
            if let storedStart = store.sessionStart, let storedEnd = store.sessionEnd, storedEnd > storedStart {
                restoredStatistics.recordFocusSession(
                    from: storedStart,
                    to: storedEnd,
                    completed: true,
                    pruningRelativeTo: currentDate
                )
                statisticsChanged = true
            }
            store.clearSession()
            initialSessionStart = nil
            initialSessionEnd = nil
        }

        // A block can end while Focusward is not running. Its saved time ends when the block ended.
        if restoredStatistics.settleBlockedSpans(at: currentDate) {
            statisticsChanged = true
        }
        if initialSessionEnd == nil, restoredStatistics.endBlockedSpans(source: .session, at: currentDate) {
            statisticsChanged = true
        }
        if !restoredDailyLimits.isActive {
            if restoredStatistics.endBlockedSpans(source: .dailyLimit, at: currentDate) {
                statisticsChanged = true
            }
        } else {
            let openDailyDomains = restoredStatistics.openBlockedSpans
                .filter { $0.value.source == .dailyLimit }
                .map(\.key)
            for domain in openDailyDomains {
                guard let site = restoredDailyLimits.site(for: domain), site.isEnabled else {
                    if restoredStatistics.endBlockedSpans(source: .dailyLimit, domain: domain, at: currentDate) {
                        statisticsChanged = true
                    }
                    continue
                }
                if let activeBreak = site.activeBreak {
                    let endDate = min(activeBreak.start, currentDate)
                    if restoredStatistics.endBlockedSpans(
                        source: .dailyLimit,
                        domain: domain,
                        at: endDate,
                        pruningRelativeTo: currentDate
                    ) {
                        statisticsChanged = true
                    }
                }
            }
        }

        self.store = store
        self.browserAutomation = browserAutomation
        self.monitorsBrowsersAutomatically = monitorsBrowsersAutomatically
        self.now = now
        self.sessionSites = store.sessionSites
        self.durationOption = initialDurationOption
        self.customDurationMinutes = initialCustomDurationMinutes
        self.unlockFrictionDelay = store.unlockFrictionDelay
        self.sessionStart = initialSessionStart
        self.sessionEnd = initialSessionEnd
        self.dailyLimits = restoredDailyLimits
        self.dailyLimitsMessage = initialDailyLimitsMessage
        self.statistics = restoredStatistics
        self.statisticsClockFormat = store.statisticsClockFormat

        if statisticsChanged {
            persistStatistics()
        }

        refreshDailyLimits(at: currentDate)
        updateMonitor()
    }

    var domains: [String] {
        sessionSites.filter(\.isBlocked).map(\.domain)
    }

    var allowedSessionSitesCount: Int {
        sessionSites.filter { !$0.isBlocked }.count
    }

    var isSessionActive: Bool {
        isSessionActive(at: now())
    }

    var usesCustomDuration: Bool {
        durationOption == .custom
    }

    var customHours: Int {
        FocusDuration.components(totalMinutes: customDurationMinutes).hours
    }

    var customMinutes: Int {
        FocusDuration.components(totalMinutes: customDurationMinutes).minutes
    }

    var selectedDurationMinutes: Int {
        switch durationOption {
        case .preset(let minutes): minutes
        case .custom: customDurationMinutes
        }
    }

    var canStartSession: Bool {
        !domains.isEmpty && selectedDurationMinutes > 0
    }

    var isProtectionActive: Bool {
        isSessionActive || dailyLimits.isActive
    }

    var canActivateDailyLimits: Bool {
        !dailyLimits.enabledSites.isEmpty
    }

    // While a session runs, the session message has priority over the Daily Limits message.
    var protectionStatusMessage: String {
        !isSessionActive && dailyLimits.isActive ? dailyLimitsMessage : automationMessage
    }

    func sessionSecondsLeft(at date: Date) -> Int {
        guard let sessionEnd else { return 0 }
        let remaining = sessionEnd.timeIntervalSince(date)
        guard remaining.isFinite, remaining > 0 else { return 0 }
        guard remaining < Double(Int.max) else { return Int.max }
        return Int(remaining)
    }

    func sessionProgress(at date: Date) -> Double? {
        guard let sessionStart, let sessionEnd else { return nil }
        let total = sessionEnd.timeIntervalSince(sessionStart)
        guard total > 0 else { return nil }
        return min(max(date.timeIntervalSince(sessionStart) / total, 0), 1)
    }

    func addDraftDomain() {
        guard addSessionSite(draftDomain) else { return }
        draftDomain = ""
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
        guard !isSessionActive else { return }
        guard let index = sessionSites.firstIndex(where: { $0.domain == domain }) else { return }
        guard sessionSites[index].isBlocked != isBlocked else { return }
        sessionSites[index].isBlocked = isBlocked
        store.sessionSites = sessionSites
    }

    func removeDomain(_ domain: String) {
        guard !isSessionActive else { return }
        sessionSites.removeAll { $0.domain == domain }
        store.sessionSites = sessionSites
    }

    func selectDuration(_ option: DurationOption) {
        if case .preset(let minutes) = option, !FocusDuration.presets.contains(minutes) {
            return
        }
        durationOption = option
        persistPreferredDuration()
    }

    func setCustomDuration(hours: Int, minutes: Int) {
        customDurationMinutes = FocusDuration.totalMinutes(hours: hours, minutes: minutes)
        durationOption = .custom
        persistPreferredDuration()
    }

    func setCustomHours(_ hours: Int) {
        customDurationMinutes = FocusDuration.totalMinutes(hours: hours, minutes: customMinutes)
        persistPreferredDuration()
    }

    func setCustomMinutes(_ minutes: Int) {
        customDurationMinutes = FocusDuration.totalMinutes(hours: customHours, minutes: minutes)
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
        redirectedTabCount = 0
        automationMessage = "Starting browser monitoring…"
        store.sessionStart = start
        store.sessionEnd = end
        endDailyBreaksBlockedBySession()
        updateMonitor()
    }

    func setDailyDraftAllowanceMinutes(_ minutes: Int) {
        guard !dailyLimits.isActive else { return }
        dailyDraftAllowanceMinutes = DailyLimits.clampedAllowance(minutes)
    }

    func addDailyDraftSite() {
        guard !dailyLimits.isActive else { return }
        guard let normalized = DomainMatcher.normalizeRule(dailyDraftDomain) else { return }
        if let existing = dailyLimits.overlappingSite(for: normalized) {
            dailyLimitsMessage = existing.domain == normalized
                ? "A daily limit already exists for \(normalized)"
                : "\(normalized) overlaps the rule for \(existing.domain)"
            return
        }

        guard dailyLimits.addSite(
            domain: normalized,
            allowanceMinutes: dailyDraftAllowanceMinutes,
            at: now()
        ) else {
            return
        }

        dailyDraftDomain = ""
        dailyLimitsMessage = "Added \(normalized)"
        persistDailyLimits()
    }

    func updateDailyAllowance(for domain: String, minutes: Int) {
        refreshDailyLimits()
        guard dailyLimits.updateAllowance(for: domain, minutes: minutes) else { return }
        dailyLimitsMessage = "Updated \(domain)"
        persistDailyLimits()
    }

    func stepDailyAllowance(for domain: String, deltaMinutes: Int) {
        guard let site = dailyLimits.site(for: domain) else { return }
        updateDailyAllowance(for: domain, minutes: site.allowanceMinutes + deltaMinutes)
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
        if !active, statistics.endBlockedSpans(source: .dailyLimit, at: date) {
            persistStatistics()
        }
        updateMonitor()
    }

    func canStartDailyBreak(for domain: String) -> Bool {
        guard
            dailyLimits.isActive,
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
        if statistics.endBlockedSpans(source: .dailyLimit, domain: domain, at: date) {
            persistStatistics()
        }
    }

    func endDailyBreak(for domain: String) {
        guard dailyLimits.endBreak(for: domain, at: now()) else { return }
        persistDailyLimits()
    }

    func refreshDailyLimits(at date: Date? = nil) {
        let previousDailyLimits = dailyLimits
        dailyLimits.refresh(at: date ?? now())
        if dailyLimits != previousDailyLimits {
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

    func recordFrictionSave() {
        statistics.recordFrictionSave(at: now())
        persistStatistics()
    }

    func setStatisticsClockFormat(_ format: StatisticsClockFormat) {
        statisticsClockFormat = format
        store.statisticsClockFormat = format
    }

    func statisticsSummary(
        for timeframe: StatisticsTimeframe,
        at date: Date? = nil,
        calendar: Calendar = .current
    ) -> StatisticsSummary {
        let queryDate = date ?? now()
        return statistics.summary(
            for: timeframe,
            asOf: queryDate,
            activeSessionStart: sessionStart,
            activeSessionEnd: sessionEnd,
            clockFormat: statisticsClockFormat,
            calendar: calendar
        )
    }

    private func isSessionActive(at date: Date) -> Bool {
        guard let sessionEnd else { return false }
        return sessionEnd > date
    }

    private func updateMonitor() {
        updateSessionExpiryTimer()
        let needsMonitor = sessionEnd != nil || dailyLimits.isActive
        guard needsMonitor else {
            monitorTask?.cancel()
            monitorTask = nil
            return
        }
        guard monitorsBrowsersAutomatically, monitorTask == nil else { return }

        monitorTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.monitorBrowsers(at: self.now())
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func updateSessionExpiryTimer() {
        sessionExpiryTask?.cancel()
        sessionExpiryTask = nil
        guard monitorsBrowsersAutomatically, let end = sessionEnd else { return }

        sessionExpiryTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let current = self.now()
                let remaining = end.timeIntervalSince(current)
                if remaining <= 0 {
                    self.completeSessionIfExpired(at: current)
                    return
                }
                let sleepInterval = min(remaining, 1.0)
                try? await Task.sleep(for: .seconds(sleepInterval))
            }
        }
    }

    func monitorBrowsers(at date: Date) async {
        completeSessionIfExpired(at: date)
        guard sessionEnd != nil || dailyLimits.isActive else { return }
        refreshDailyLimits(at: date)
        let settledBlockedSpans = statistics.settleBlockedSpans(at: date)

        // The session or Daily Limits can end while browsers answer. Each step reads the current state.
        let scan = await browserAutomation.scan()
        var errors = scan.errors
        var sessionRedirects = 0
        var dailyRedirects = 0

        for snapshot in scan.tabs {
            guard let hostname = DomainMatcher.hostname(from: snapshot.url) else { continue }

            if let sessionEnd, sessionEnd > date, DomainMatcher.isBlocked(hostname: hostname, by: domains) {
                let matchedRule = domains.first { DomainMatcher.isBlocked(hostname: hostname, by: [$0]) } ?? hostname
                do {
                    let destination = try shieldURL(blockEnd: sessionEnd, hostname: hostname, mode: "session")
                    if try await browserAutomation.redirect(snapshot, to: destination) {
                        sessionRedirects += 1
                        statistics.recordBlockedAttempt(domain: matchedRule, at: date)
                        if self.sessionEnd == sessionEnd, sessionEnd > date {
                            statistics.beginBlockedSpan(domain: matchedRule, source: .session, at: date, until: sessionEnd)
                        }
                    }
                } catch {
                    errors.append(error.localizedDescription)
                }
            } else if
                let site = dailyLimits.blockingSite(for: hostname),
                let reset = dailyLimits.nextReset()
            {
                do {
                    let destination = try shieldURL(
                        blockEnd: reset,
                        hostname: hostname,
                        mode: "daily",
                        breakMinutesLeft: site.remainingMinutes,
                        isBreakBlockedBySession: isBlockedBySession(site.domain, at: date)
                    )
                    if try await browserAutomation.redirect(snapshot, to: destination) {
                        dailyRedirects += 1
                        statistics.recordBlockedAttempt(domain: site.domain, at: date)
                        if dailyLimits.blockingSite(for: hostname)?.domain == site.domain {
                            statistics.beginBlockedSpan(domain: site.domain, source: .dailyLimit, at: date, until: reset)
                        }
                    }
                } catch {
                    errors.append(error.localizedDescription)
                }
            }
        }

        if settledBlockedSpans || sessionRedirects > 0 || dailyRedirects > 0 {
            persistStatistics()
        }

        if sessionEnd != nil {
            redirectedTabCount += sessionRedirects
            if let firstError = errors.first {
                automationMessage = firstError
            } else {
                automationMessage = sessionRedirects > 0
                    ? blockedTabsMessage(count: sessionRedirects)
                    : "Browser monitoring active"
            }
        }
        if dailyLimits.isActive {
            dailyRedirectedTabCount += dailyRedirects
            if let firstError = errors.first {
                dailyLimitsMessage = firstError
            } else {
                dailyLimitsMessage = dailyRedirects > 0
                    ? blockedTabsMessage(count: dailyRedirects)
                    : "Browser monitoring active"
            }
        }
    }

    private func shieldURL(
        blockEnd: Date,
        hostname: String,
        mode: String,
        breakMinutesLeft: Int? = nil,
        isBreakBlockedBySession: Bool = false
    ) throws -> URL {
        guard
            let resource = Bundle.main.url(forResource: "blocked", withExtension: "html"),
            var components = URLComponents(url: resource, resolvingAgainstBaseURL: false)
        else {
            throw ShieldPageError()
        }

        let rawEndSeconds = blockEnd.timeIntervalSince1970
        let endSeconds: Int
        if rawEndSeconds.isFinite, rawEndSeconds > 0 {
            endSeconds = rawEndSeconds < Double(Int.max) ? Int(rawEndSeconds) : Int.max
        } else {
            endSeconds = 0
        }

        var queryItems = [
            URLQueryItem(name: "end", value: String(endSeconds)),
            URLQueryItem(name: "host", value: hostname),
            URLQueryItem(name: "mode", value: mode),
        ]
        if let breakMinutesLeft {
            queryItems.append(URLQueryItem(name: "left", value: String(breakMinutesLeft)))
        }
        if isBreakBlockedBySession {
            queryItems.append(URLQueryItem(name: "session", value: "1"))
        }
        var fragmentEncoder = URLComponents()
        fragmentEncoder.queryItems = queryItems
        components.percentEncodedFragment = fragmentEncoder.percentEncodedQuery
        guard let url = components.url else { throw ShieldPageError() }
        return url
    }

    private func blockedTabsMessage(count: Int) -> String {
        "Blocked \(count) browser tab\(count == 1 ? "" : "s")"
    }

    private func finishSession(
        message: String,
        completed: Bool,
        at date: Date,
        pruningRelativeTo referenceDate: Date? = nil
    ) {
        var didUpdateStatistics = false
        let effectiveEnd = sessionEnd.map { min(date, $0) } ?? date
        let pruneReference = referenceDate ?? effectiveEnd
        if let start = sessionStart, effectiveEnd > start {
            statistics.recordFocusSession(
                from: start,
                to: effectiveEnd,
                completed: completed,
                pruningRelativeTo: pruneReference
            )
            didUpdateStatistics = true
        }
        if statistics.endBlockedSpans(
            source: .session,
            at: effectiveEnd,
            pruningRelativeTo: pruneReference
        ) {
            didUpdateStatistics = true
        }
        if didUpdateStatistics {
            persistStatistics()
        }
        sessionStart = nil
        sessionEnd = nil
        store.clearSession()
        automationMessage = message
        updateMonitor()
    }

    private func endDailyBreaksBlockedBySession() {
        let previousDailyLimits = dailyLimits
        dailyLimits.endBreaks(overlapping: domains, at: now())
        if dailyLimits != previousDailyLimits {
            persistDailyLimits()
        }
    }

    private func persistPreferredDuration() {
        guard selectedDurationMinutes > 0 else { return }
        store.preferredDurationMinutes = selectedDurationMinutes
    }

    private func persistDailyLimits() {
        do {
            try store.saveDailyLimits(dailyLimits)
        } catch {
            dailyLimitsMessage = "Focusward could not save the Daily Limits. \(error.localizedDescription)"
        }
    }

    private func persistStatistics() {
        try? store.saveStatistics(statistics)
    }
}
