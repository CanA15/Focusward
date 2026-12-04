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
        static let earlyEndReadyAt = "earlyEndReadyAt"
        static let earlyEndRemainingSeconds = "earlyEndRemainingSeconds"
        static let dailyLimits = "dailyLimits"
        static let unreadableDailyLimits = "unreadableDailyLimits"
        static let focusStatistics = "focusStatistics"
        static let unreadableFocusStatistics = "unreadableFocusStatistics"
        static let statisticsClockFormat = "statisticsClockFormat"
    }

    private static let maxStoredSites = 500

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
            if let data = defaults.data(forKey: Key.sessionSites) {
                do {
                    let decoded = try PropertyListDecoder().decode([SessionSite].self, from: data)
                    var uniqueByDomain: [String: Bool] = [:]
                    for site in decoded {
                        guard let normalized = DomainMatcher.normalizeRule(site.domain) else { continue }
                        if uniqueByDomain[normalized] == nil && uniqueByDomain.count >= Self.maxStoredSites {
                            continue
                        }
                        uniqueByDomain[normalized] = (uniqueByDomain[normalized] ?? false) || site.isBlocked
                    }
                    return uniqueByDomain
                        .map { SessionSite(domain: $0.key, isBlocked: $0.value) }
                        .sorted { $0.domain < $1.domain }
                } catch {
                    defaults.set(data, forKey: Key.unreadableSessionSites)
                    defaults.removeObject(forKey: Key.sessionSites)
                }
            }
            return domains
                .compactMap { DomainMatcher.normalizeRule($0) }
                .reduce(into: Set<String>()) { set, domain in
                    if set.count < Self.maxStoredSites {
                        set.insert(domain)
                    }
                }
                .sorted()
                .map { SessionSite(domain: $0, isBlocked: true) }
        }
        set {
            let bounded = Array(newValue.prefix(Self.maxStoredSites))
            if let data = try? PropertyListEncoder().encode(bounded) {
                defaults.set(data, forKey: Key.sessionSites)
            }
            domains = bounded.filter(\.isBlocked).map(\.domain)
        }
    }

    var unlockFrictionDelay: UnlockFrictionDelay {
        get {
            let stored = defaults.integer(forKey: Key.unlockFrictionSeconds)
            return UnlockFrictionDelay(rawValue: stored) ?? .defaultDelay
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.unlockFrictionSeconds)
        }
    }

    var statisticsClockFormat: StatisticsClockFormat {
        get {
            guard let raw = defaults.string(forKey: Key.statisticsClockFormat) else {
                return .defaultFormat
            }
            return StatisticsClockFormat(rawValue: raw) ?? .defaultFormat
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.statisticsClockFormat)
        }
    }

    var sessionStart: Date? {
        get { date(forKey: Key.sessionStart) }
        set { set(newValue, forKey: Key.sessionStart) }
    }

    var sessionEnd: Date? {
        get { date(forKey: Key.sessionEnd) }
        set { set(newValue, forKey: Key.sessionEnd) }
    }

    var preferredDurationMinutes: Int {
        get {
            let stored = defaults.integer(forKey: Key.preferredDurationMinutes)
            guard stored > 0 else { return FocusDuration.defaultMinutes }
            return min(stored, FocusDuration.maximumMinutes)
        }
        set {
            defaults.set(
                min(max(newValue, 1), FocusDuration.maximumMinutes),
                forKey: Key.preferredDurationMinutes
            )
        }
    }

    // An unreadable value moves to a separate key, so that a later save cannot replace the user's data.
    func loadDailyLimits() throws -> DailyLimits? {
        guard let data = defaults.data(forKey: Key.dailyLimits) else { return nil }
        do {
            return try PropertyListDecoder().decode(DailyLimits.self, from: data)
        } catch {
            defaults.set(data, forKey: Key.unreadableDailyLimits)
            defaults.removeObject(forKey: Key.dailyLimits)
            throw error
        }
    }

    func saveDailyLimits(_ dailyLimits: DailyLimits) throws {
        defaults.set(try PropertyListEncoder().encode(dailyLimits), forKey: Key.dailyLimits)
    }

    // An unreadable value moves to a separate key, so that a later save cannot replace the user's data.
    func loadStatistics() throws -> FocusStatistics? {
        guard let data = defaults.data(forKey: Key.focusStatistics) else { return nil }
        do {
            return try PropertyListDecoder().decode(FocusStatistics.self, from: data)
        } catch {
            defaults.set(data, forKey: Key.unreadableFocusStatistics)
            defaults.removeObject(forKey: Key.focusStatistics)
            throw error
        }
    }

    func saveStatistics(_ statistics: FocusStatistics) throws {
        defaults.set(try PropertyListEncoder().encode(statistics), forKey: Key.focusStatistics)
    }

    func clearSession() {
        sessionStart = nil
        sessionEnd = nil
        // Earlier versions saved an early-end cooldown. Remove the stale values.
        defaults.removeObject(forKey: Key.earlyEndReadyAt)
        defaults.removeObject(forKey: Key.earlyEndRemainingSeconds)
    }

    private func date(forKey key: String) -> Date? {
        let timestamp = defaults.double(forKey: key)
        guard timestamp.isFinite, timestamp > 0, timestamp < Double(Int.max) else {
            return nil
        }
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
