import Foundation

final class SessionStore {
    private enum Key {
        static let domains = "domains"
        static let sessionSites = "sessionSites"
        static let unreadableSessionSites = "unreadableSessionSites"
        static let preferredDurationMinutes = "preferredDurationMinutes"
        static let unlockFrictionSeconds = "unlockFrictionSeconds"
        static let sessionStart = "sessionStart"
        static let sessionEnd = "sessionEnd"
        static let sessionPauses = "sessionPauses"
        static let sessionSleepStart = "sessionSleepStart"
        static let earlyEndReadyAt = "earlyEndReadyAt"
        static let earlyEndRemainingSeconds = "earlyEndRemainingSeconds"
        static let dailyLimits = "dailyLimits"
        static let unreadableDailyLimits = "unreadableDailyLimits"
        static let focusStatistics = "focusStatistics"
        static let unreadableFocusStatistics = "unreadableFocusStatistics"
        static let statisticsClockFormat = "statisticsClockFormat"
    }

    private static let maxStoredSites = 500
    static let maxStoredPauses = 500

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var domains: [String] {
        get { defaults.stringArray(forKey: Key.domains) ?? [] }
        set { defaults.set(newValue, forKey: Key.domains) }
    }

    var sessionSites: [SessionSite] {
        get {
            if let decoded = try? loadPlist(
                [SessionSite].self,
                forKey: Key.sessionSites,
                unreadableKey: Key.unreadableSessionSites
            ) {
                var uniqueByDomain: [String: Bool] = [:]
                for site in decoded {
                    guard let normalized = DomainMatcher.normalizeRule(site.domain) else { continue }
                    if uniqueByDomain[normalized] == nil && uniqueByDomain.count >= Self.maxStoredSites {
                        continue
                    }
                    uniqueByDomain[normalized] = (uniqueByDomain[normalized] ?? false) || site.isBlocked
                }
                return
                    uniqueByDomain
                    .map { SessionSite(domain: $0.key, isBlocked: $0.value) }
                    .sorted { $0.domain < $1.domain }
            }
            return
                domains
                .compactMap(DomainMatcher.normalizeRule)
                .reduce(into: Set<String>()) { set, domain in
                    if set.count < Self.maxStoredSites { set.insert(domain) }
                }
                .sorted()
                .map { SessionSite(domain: $0, isBlocked: true) }
        }
        set {
            let bounded = Array(newValue.prefix(Self.maxStoredSites))
            try? savePlist(bounded, forKey: Key.sessionSites)
            domains = bounded.filter(\.isBlocked).map(\.domain)
        }
    }

    var unlockFrictionDelay: UnlockFrictionDelay {
        get { UnlockFrictionDelay(rawValue: defaults.integer(forKey: Key.unlockFrictionSeconds)) ?? .defaultDelay }
        set { defaults.set(newValue.rawValue, forKey: Key.unlockFrictionSeconds) }
    }

    var statisticsClockFormat: StatisticsClockFormat {
        get {
            defaults.string(forKey: Key.statisticsClockFormat)
                .flatMap(StatisticsClockFormat.init) ?? .defaultFormat
        }
        set { defaults.set(newValue.rawValue, forKey: Key.statisticsClockFormat) }
    }

    var sessionStart: Date? {
        get { date(forKey: Key.sessionStart) }
        set { set(newValue, forKey: Key.sessionStart) }
    }

    var sessionEnd: Date? {
        get { date(forKey: Key.sessionEnd) }
        set { set(newValue, forKey: Key.sessionEnd) }
    }

    // Periods during the current session when the Mac slept. Unreadable or impossible values are dropped.
    var sessionPauses: [DateInterval] {
        get {
            guard let data = defaults.data(forKey: Key.sessionPauses),
                  let decoded = try? PropertyListDecoder().decode([DateInterval].self, from: data)
            else {
                return []
            }
            return Array(decoded.filter(Self.isValidPause).suffix(Self.maxStoredPauses))
        }
        set {
            let bounded = Array(newValue.filter(Self.isValidPause).suffix(Self.maxStoredPauses))
            if bounded.isEmpty {
                defaults.removeObject(forKey: Key.sessionPauses)
            } else {
                try? savePlist(bounded, forKey: Key.sessionPauses)
            }
        }
    }

    var sessionSleepStart: Date? {
        get { date(forKey: Key.sessionSleepStart) }
        set { set(newValue, forKey: Key.sessionSleepStart) }
    }

    var preferredDurationMinutes: Int {
        get {
            let stored = defaults.integer(forKey: Key.preferredDurationMinutes)
            return stored > 0 ? min(stored, FocusDuration.maximumMinutes) : FocusDuration.defaultMinutes
        }
        set {
            defaults.set(min(max(newValue, 1), FocusDuration.maximumMinutes), forKey: Key.preferredDurationMinutes)
        }
    }

    func loadDailyLimits() throws -> DailyLimits? {
        try loadPlist(DailyLimits.self, forKey: Key.dailyLimits, unreadableKey: Key.unreadableDailyLimits)
    }

    func saveDailyLimits(_ dailyLimits: DailyLimits) throws {
        try savePlist(dailyLimits, forKey: Key.dailyLimits)
    }

    func loadStatistics() throws -> FocusStatistics? {
        try loadPlist(FocusStatistics.self, forKey: Key.focusStatistics, unreadableKey: Key.unreadableFocusStatistics)
    }

    func saveStatistics(_ statistics: FocusStatistics) throws {
        try savePlist(statistics, forKey: Key.focusStatistics)
    }

    func clearSession() {
        sessionStart = nil
        sessionEnd = nil
        sessionPauses = []
        sessionSleepStart = nil
        // Earlier versions saved an early-end cooldown. Remove the stale values.
        defaults.removeObject(forKey: Key.earlyEndReadyAt)
        defaults.removeObject(forKey: Key.earlyEndRemainingSeconds)
    }

    // An unreadable value moves to a separate key, so that a later save cannot replace the user's data.
    private func loadPlist<T: Decodable>(_ type: T.Type, forKey key: String, unreadableKey: String) throws -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        do {
            return try PropertyListDecoder().decode(type, from: data)
        } catch {
            defaults.set(data, forKey: unreadableKey)
            defaults.removeObject(forKey: key)
            throw error
        }
    }

    private func savePlist<T: Encodable>(_ value: T, forKey key: String) throws {
        defaults.set(try PropertyListEncoder().encode(value), forKey: key)
    }

    private static func isValidPause(_ pause: DateInterval) -> Bool {
        let start = pause.start.timeIntervalSince1970
        return start.isFinite && start > 0 && start < Double(Int.max)
            && pause.duration.isFinite && pause.duration > 0
            && pause.duration <= TimeInterval(FocusDuration.maximumMinutes * 60)
    }

    private func date(forKey key: String) -> Date? {
        let timestamp = defaults.double(forKey: key)
        guard timestamp.isFinite, timestamp > 0, timestamp < Double(Int.max) else { return nil }
        return Date(timeIntervalSince1970: timestamp)
    }

    private func set(_ date: Date?, forKey key: String) {
        if let date {
            defaults.set(date.timeIntervalSince1970, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }
}
