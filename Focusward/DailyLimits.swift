import Foundation

struct DailyBreak: Codable, Equatable {
    let start: Date
    let end: Date

    func secondsLeft(at date: Date) -> Int {
        let remaining = end.timeIntervalSince(date)
        guard remaining.isFinite, remaining > 0 else { return 0 }
        let ceiling = ceil(remaining)
        guard ceiling < Double(Int.max) else { return Int.max }
        return Int(ceiling)
    }
}

struct DailyLimitSite: Codable, Equatable, Identifiable {
    let domain: String
    var allowanceMinutes: Int
    var isEnabled: Bool
    private(set) var usedSeconds: TimeInterval
    private(set) var activeBreak: DailyBreak?
    private(set) var breakCount: Int

    var id: String { domain }

    var allowanceSeconds: TimeInterval {
        TimeInterval(allowanceMinutes * 60)
    }

    // A running break reserves its full length when it starts.
    var remainingSeconds: TimeInterval {
        max(0, allowanceSeconds - usedSeconds)
    }

    var remainingMinutes: Int {
        Int(remainingSeconds / 60)
    }

    var isReached: Bool {
        isEnabled && activeBreak == nil && remainingMinutes == 0
    }

    // The last option always uses all the break time left.
    var breakLengthOptions: [Int] {
        guard isEnabled, remainingMinutes > 0 else { return [] }
        return [1, 5, 10, 15, 30].filter { $0 < remainingMinutes } + [remainingMinutes]
    }

    var defaultBreakMinutes: Int {
        min(5, remainingMinutes)
    }

    var usedMinutes: Int {
        Int((usedSeconds / 60).rounded(.up))
    }

    init(domain: String, allowanceMinutes: Int, isEnabled: Bool = true) {
        self.domain = domain
        self.allowanceMinutes = DailyLimits.clampedAllowance(allowanceMinutes)
        self.isEnabled = isEnabled
        usedSeconds = 0
        activeBreak = nil
        breakCount = 0
    }

    // Daily limits saved before breaks or per-site toggles existed have no break or isEnabled fields.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawDomain = try container.decode(String.self, forKey: .domain)
        guard let normalized = DomainMatcher.normalizeRule(rawDomain) else {
            throw DecodingError.dataCorruptedError(
                forKey: .domain,
                in: container,
                debugDescription: "Invalid domain in DailyLimitSite"
            )
        }
        domain = normalized
        allowanceMinutes = DailyLimits.clampedAllowance(
            try container.decode(Int.self, forKey: .allowanceMinutes)
        )
        isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        let decodedUsedSeconds = try container.decode(TimeInterval.self, forKey: .usedSeconds)
        let maxUsedSeconds = TimeInterval(allowanceMinutes * 60)
        usedSeconds = decodedUsedSeconds.isFinite ? min(max(0, decodedUsedSeconds), maxUsedSeconds) : 0
        activeBreak = try container.decodeIfPresent(DailyBreak.self, forKey: .activeBreak)
        breakCount = max(0, try container.decodeIfPresent(Int.self, forKey: .breakCount) ?? 0)
    }

    func remainingMinutes(afterBreakOf minutes: Int) -> Int {
        max(0, remainingMinutes - minutes)
    }

    mutating func startBreak(minutes: Int, at date: Date) -> Bool {
        let length = TimeInterval(minutes) * 60
        guard isEnabled, activeBreak == nil, minutes > 0, length <= remainingSeconds else {
            return false
        }

        activeBreak = DailyBreak(start: date, end: date.addingTimeInterval(length))
        usedSeconds += length
        breakCount += 1
        return true
    }

    // An early end charges the time used, rounded up to whole minutes.
    mutating func endBreak(at date: Date) {
        guard let activeBreak else { return }
        let length = activeBreak.end.timeIntervalSince(activeBreak.start)
        guard length.isFinite, length > 0 else {
            self.activeBreak = nil
            return
        }
        let elapsed = min(max(date.timeIntervalSince(activeBreak.start), 0), length)
        let charged = (elapsed / 60).rounded(.up) * 60
        usedSeconds = max(0, usedSeconds - (length - min(charged, length)))
        self.activeBreak = nil
    }

    mutating func expireBreak(at date: Date) {
        guard let activeBreak, date >= activeBreak.end else { return }
        self.activeBreak = nil
    }

    mutating func resetDay() {
        usedSeconds = 0
        activeBreak = nil
        breakCount = 0
    }
}

struct DailyLimits: Codable, Equatable {
    static let allowanceRange = 0 ... 1_440
    static let maxStoredSites = 500

    private(set) var isActive: Bool
    private(set) var periodStart: Date
    private(set) var sites: [DailyLimitSite]

    init(now: Date, calendar: Calendar = .current) {
        isActive = false
        periodStart = calendar.startOfDay(for: now)
        sites = []
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isActive = try container.decode(Bool.self, forKey: .isActive)
        periodStart = try container.decode(Date.self, forKey: .periodStart)
        let decodedSites = try container.decode([DailyLimitSite].self, forKey: .sites)
        var sanitized: [DailyLimitSite] = []
        for site in decodedSites {
            guard sanitized.count < Self.maxStoredSites else { break }
            if !sanitized.contains(where: { DomainMatcher.rulesOverlap($0.domain, site.domain) }) {
                sanitized.append(site)
            }
        }
        sanitized.sort { $0.domain < $1.domain }
        sites = sanitized
    }

    mutating func setActive(
        _ active: Bool,
        at date: Date,
        calendar: Calendar = .current
    ) {
        refresh(at: date, calendar: calendar)
        isActive = active
        guard !active else { return }
        for index in sites.indices {
            sites[index].endBreak(at: date)
        }
    }

    @discardableResult
    mutating func addSite(
        domain: String,
        allowanceMinutes: Int,
        at date: Date,
        calendar: Calendar = .current
    ) -> Bool {
        guard !isActive else { return false }
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return false }
        guard overlappingSite(for: normalized) == nil else { return false }

        refresh(at: date, calendar: calendar)
        sites.append(
            DailyLimitSite(
                domain: normalized,
                allowanceMinutes: Self.clampedAllowance(allowanceMinutes)
            )
        )
        sites.sort { $0.domain < $1.domain }
        return true
    }

    @discardableResult
    mutating func updateAllowance(for domain: String, minutes: Int) -> Bool {
        guard !isActive else { return false }
        guard let index = sites.firstIndex(where: { $0.domain == domain }) else {
            return false
        }

        sites[index].allowanceMinutes = Self.clampedAllowance(minutes)
        return true
    }

    @discardableResult
    mutating func setSiteEnabled(_ enabled: Bool, for domain: String) -> Bool {
        guard !isActive else { return false }
        guard let index = sites.firstIndex(where: { $0.domain == domain }) else {
            return false
        }

        sites[index].isEnabled = enabled
        return true
    }

    @discardableResult
    mutating func removeSite(domain: String) -> Bool {
        guard !isActive else { return false }
        guard let index = sites.firstIndex(where: { $0.domain == domain }) else {
            return false
        }

        sites.remove(at: index)
        return true
    }

    @discardableResult
    mutating func startBreak(
        for domain: String,
        minutes: Int,
        at date: Date,
        calendar: Calendar = .current
    ) -> Bool {
        refresh(at: date, calendar: calendar)
        guard isActive, let index = sites.firstIndex(where: { $0.domain == domain }) else {
            return false
        }

        return sites[index].startBreak(minutes: minutes, at: date)
    }

    @discardableResult
    mutating func endBreak(
        for domain: String,
        at date: Date,
        calendar: Calendar = .current
    ) -> Bool {
        refresh(at: date, calendar: calendar)
        guard
            let index = sites.firstIndex(where: { $0.domain == domain }),
            sites[index].activeBreak != nil
        else {
            return false
        }

        sites[index].endBreak(at: date)
        return true
    }

    mutating func endBreaks(
        overlapping rules: [String],
        at date: Date,
        calendar: Calendar = .current
    ) {
        refresh(at: date, calendar: calendar)
        for index in sites.indices
        where rules.contains(where: { DomainMatcher.rulesOverlap($0, sites[index].domain) }) {
            sites[index].endBreak(at: date)
        }
    }

    mutating func refresh(at date: Date, calendar: Calendar = .current) {
        let currentPeriodStart = calendar.startOfDay(for: date)
        guard currentPeriodStart != periodStart else {
            for index in sites.indices {
                sites[index].expireBreak(at: date)
            }
            return
        }

        periodStart = currentPeriodStart
        for index in sites.indices {
            sites[index].resetDay()
        }
    }

    func site(for domain: String) -> DailyLimitSite? {
        sites.first { $0.domain == domain }
    }

    var enabledSites: [DailyLimitSite] {
        sites.filter(\.isEnabled)
    }

    var reachedSitesCount: Int {
        guard isActive else { return 0 }
        return enabledSites.filter(\.isReached).count
    }

    var totalUsedMinutes: Int {
        enabledSites.reduce(0) { $0 + min($1.usedMinutes, $1.allowanceMinutes) }
    }

    var totalAllowanceMinutes: Int {
        enabledSites.reduce(0) { $0 + $1.allowanceMinutes }
    }

    var sitesOnBreak: [DailyLimitSite] {
        sites.filter { $0.activeBreak != nil }
    }

    // Call refresh first so that a break that has ended no longer opens its site.
    func blockingSite(for hostname: String) -> DailyLimitSite? {
        guard isActive else { return nil }
        return sites.first {
            $0.isEnabled
                && DomainMatcher.isBlocked(hostname: hostname, by: [$0.domain])
                && $0.activeBreak == nil
        }
    }

    func overlappingSite(for domain: String) -> DailyLimitSite? {
        sites.first { DomainMatcher.rulesOverlap($0.domain, domain) }
    }

    func nextReset(calendar: Calendar = .current) -> Date? {
        calendar.date(byAdding: .day, value: 1, to: periodStart)
    }

    static func clampedAllowance(_ minutes: Int) -> Int {
        min(max(minutes, allowanceRange.lowerBound), allowanceRange.upperBound)
    }
}
