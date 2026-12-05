import Foundation

enum StatisticsTimeframe: String, CaseIterable, Identifiable, Sendable {
    case today = "Today"
    case sevenDays = "7 Days"
    case thirtyDays = "30 Days"

    var id: Self { self }

    var dayCount: Int {
        switch self {
        case .today: 1
        case .sevenDays: 7
        case .thirtyDays: 30
        }
    }
}

enum StatisticsClockFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case twelveHour = "AM/PM"
    case twentyFourHour = "24h"

    static let defaultFormat: StatisticsClockFormat = .twelveHour

    var id: Self { self }

    var todayBucketLabels: [String] {
        switch self {
        case .twelveHour: ["12 AM", "4 AM", "8 AM", "12 PM", "4 PM", "8 PM"]
        case .twentyFourHour: ["00:00", "04:00", "08:00", "12:00", "16:00", "20:00"]
        }
    }

    var todayBucketRangeLabels: [String] {
        let labels = todayBucketLabels
        let endLabel = self == .twelveHour ? "12 AM" : "24:00"
        return zip(labels, labels.dropFirst() + [endLabel]).map { "\($0) – \($1)" }
    }
}

struct FocusChartBar: Equatable, Identifiable, Sendable {
    let id: String
    let axisLabel: String
    let tooltipLabel: String
    let valueLabel: String
    let hours: Double
    let isPeak: Bool
    let showsAxisLabel: Bool
}

struct BlockedWebsiteStat: Equatable, Identifiable, Sendable {
    let domain: String
    let attempts: Int
    let savedSeconds: TimeInterval
    let relativeShare: Double

    var id: String { domain }
}

struct StatisticsSummary: Equatable, Sendable {
    let timeframe: StatisticsTimeframe
    let totalFocusSeconds: TimeInterval
    let completedSessions: Int
    let focusTrendPercent: Int?
    let totalBlockedAttempts: Int
    let distinctBlockedWebsites: Int
    let frictionSaves: Int
    let bars: [FocusChartBar]
    let topBlockedWebsites: [BlockedWebsiteStat]
}

enum BlockSource: String, Codable, Sendable {
    case session
    case dailyLimit
}

// Saved time runs in real clock time from the first blocked attempt until the block that stopped it lifts.
struct BlockedSpan: Codable, Equatable, Sendable {
    let since: Date
    let until: Date
    let source: BlockSource

    var isValid: Bool {
        let length = until.timeIntervalSince(since)
        return since.timeIntervalSinceReferenceDate.isFinite
            && length.isFinite
            && length > 0
            && length <= FocusStatistics.maxBlockedSpanSeconds
    }
}

struct DailyStatisticsRecord: Codable, Equatable, Sendable {
    static let maxDailyFocusSeconds: TimeInterval = 86_400
    static let maxHourlyFocusSeconds: TimeInterval = 3_600
    static let maxCount = 1_000_000
    static let maxDomainsPerDay = 200

    var focusedSeconds: TimeInterval
    var focusedSecondsByHour: [Int: TimeInterval]
    var completedSessions: Int
    var blockedAttemptsByDomain: [String: Int]
    var savedSecondsByDomain: [String: TimeInterval]
    var frictionSaves: Int

    init(
        focusedSeconds: TimeInterval = 0,
        focusedSecondsByHour: [Int: TimeInterval] = [:],
        completedSessions: Int = 0,
        blockedAttemptsByDomain: [String: Int] = [:],
        savedSecondsByDomain: [String: TimeInterval] = [:],
        frictionSaves: Int = 0
    ) {
        self.focusedSeconds = Self.clampFocusSeconds(focusedSeconds, max: Self.maxDailyFocusSeconds)
        self.focusedSecondsByHour = Self.sanitizeHourly(focusedSecondsByHour)
        self.completedSessions = Self.clampCount(completedSessions)
        self.blockedAttemptsByDomain = Self.sanitizeDomainMap(blockedAttemptsByDomain, clamp: Self.clampCount)
        self.savedSecondsByDomain = Self.sanitizeDomainMap(savedSecondsByDomain) {
            Self.clampFocusSeconds($0, max: Self.maxDailyFocusSeconds)
        }
        self.frictionSaves = Self.clampCount(frictionSaves)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            focusedSeconds: try c.decodeIfPresent(TimeInterval.self, forKey: .focusedSeconds) ?? 0,
            focusedSecondsByHour: try c.decodeIfPresent([Int: TimeInterval].self, forKey: .focusedSecondsByHour) ?? [:],
            completedSessions: try c.decodeIfPresent(Int.self, forKey: .completedSessions) ?? 0,
            blockedAttemptsByDomain: try c.decodeIfPresent([String: Int].self, forKey: .blockedAttemptsByDomain) ?? [:],
            savedSecondsByDomain: try c.decodeIfPresent([String: TimeInterval].self, forKey: .savedSecondsByDomain) ?? [:],
            frictionSaves: try c.decodeIfPresent(Int.self, forKey: .frictionSaves) ?? 0
        )
    }

    mutating func addFocusSeconds(_ seconds: TimeInterval, hour: Int) {
        guard seconds.isFinite, seconds > 0 else { return }
        focusedSeconds = Self.clampFocusSeconds(focusedSeconds + seconds, max: Self.maxDailyFocusSeconds)
        if (0 ..< 24).contains(hour) {
            let current = focusedSecondsByHour[hour] ?? 0
            focusedSecondsByHour[hour] = Self.clampFocusSeconds(current + seconds, max: Self.maxHourlyFocusSeconds)
        }
    }

    mutating func incrementCompletedSessions() {
        completedSessions = Self.clampCount(completedSessions + 1)
    }

    mutating func recordBlockedAttempt(domain: String) {
        Self.recordDomainMetric(&blockedAttemptsByDomain, domain: domain, delta: 1, clamp: Self.clampCount)
    }

    mutating func recordSavedTime(domain: String, seconds: TimeInterval) {
        guard seconds.isFinite, seconds > 0 else { return }
        Self.recordDomainMetric(&savedSecondsByDomain, domain: domain, delta: seconds) {
            Self.clampFocusSeconds($0, max: Self.maxDailyFocusSeconds)
        }
    }

    mutating func recordFrictionSave() {
        frictionSaves = Self.clampCount(frictionSaves + 1)
    }

    private static func recordDomainMetric<Value: Numeric>(
        _ map: inout [String: Value],
        domain: String,
        delta: Value,
        clamp: (Value) -> Value
    ) {
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return }
        if let existing = map[normalized] {
            map[normalized] = clamp(existing + delta)
        } else if map.count < maxDomainsPerDay {
            map[normalized] = clamp(delta)
        }
    }

    private static func clampFocusSeconds(_ value: TimeInterval, max upper: TimeInterval) -> TimeInterval {
        value.isFinite && value > 0 ? min(value, upper) : 0
    }

    private static func clampCount(_ value: Int) -> Int {
        min(max(value, 0), maxCount)
    }

    private static func sanitizeHourly(_ raw: [Int: TimeInterval]) -> [Int: TimeInterval] {
        raw.reduce(into: [:]) { result, entry in
            guard (0 ..< 24).contains(entry.key) else { return }
            let clamped = clampFocusSeconds(entry.value, max: maxHourlyFocusSeconds)
            if clamped > 0 { result[entry.key] = clamped }
        }
    }

    private static func sanitizeDomainMap<Value: Numeric & Comparable>(
        _ raw: [String: Value],
        clamp: (Value) -> Value
    ) -> [String: Value] {
        var normalized: [String: Value] = [:]
        for (domain, value) in raw {
            guard let clean = DomainMatcher.normalizeRule(domain) else { continue }
            let clamped = clamp(value)
            guard clamped > 0 else { continue }
            normalized[clean] = clamp((normalized[clean] ?? 0) + clamped)
        }
        guard normalized.count > maxDomainsPerDay else { return normalized }
        let top = normalized.sorted {
            $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key
        }.prefix(maxDomainsPerDay)
        return Dictionary(uniqueKeysWithValues: top.map { ($0.key, $0.value) })
    }
}

struct FocusStatistics: Codable, Equatable, Sendable {
    static let maxRetainedDays = 90
    static let maxBlockedSpanSeconds = TimeInterval(FocusDuration.maximumMinutes * 60)

    private(set) var dailyRecords: [String: DailyStatisticsRecord]
    // Websites that are still blocked after a blocked attempt, keyed by the normalized rule that blocked them.
    private(set) var openBlockedSpans: [String: BlockedSpan]

    init(
        dailyRecords: [String: DailyStatisticsRecord] = [:],
        openBlockedSpans: [String: BlockedSpan] = [:]
    ) {
        self.dailyRecords = Self.sanitizeKeys(dailyRecords)
        self.openBlockedSpans = Self.sanitizeSpans(openBlockedSpans)
    }

    // Statistics saved before saved-time spans existed have no openBlockedSpans field.
    // Unreadable spans are dropped so they never cost the rest of the history.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([String: DailyStatisticsRecord].self, forKey: .dailyRecords) ?? [:]
        let rawSpans = (try? container.decodeIfPresent([String: BlockedSpan].self, forKey: .openBlockedSpans)) ?? [:]
        dailyRecords = Self.sanitizeKeys(raw)
        openBlockedSpans = Self.sanitizeSpans(rawSpans)
    }

    mutating func recordFocusSession(
        from start: Date,
        to end: Date,
        completed: Bool,
        pruningRelativeTo referenceDate: Date? = nil,
        calendar: Calendar = .current
    ) {
        let duration = end.timeIntervalSince(start)
        guard duration.isFinite, duration > 0 else { return }

        // Cap any single recorded session to FocusDuration.maximumMinutes for defense-in-depth.
        let cappedEnd = min(end, start.addingTimeInterval(Self.maxBlockedSpanSeconds))
        var cursor = start
        var iterations = 0
        let maxIterations = FocusDuration.maximumHours + 4
        var lastSegmentDayKey: String?

        while cursor < cappedEnd && iterations < maxIterations {
            iterations += 1
            let dayKey = Self.dayKey(for: cursor, calendar: calendar)
            let hour = calendar.component(.hour, from: cursor)
            let nextHour = calendar.dateInterval(of: .hour, for: cursor)?.end ?? cursor.addingTimeInterval(3_600)
            let segmentEnd = min(cappedEnd, nextHour)
            let segmentSeconds = segmentEnd.timeIntervalSince(cursor)
            guard segmentSeconds > 0 else { break }

            updateRecord(forKey: dayKey) { $0.addFocusSeconds(segmentSeconds, hour: hour) }
            lastSegmentDayKey = dayKey
            cursor = segmentEnd
        }

        if completed, let completionDayKey = lastSegmentDayKey {
            updateRecord(forKey: completionDayKey) { $0.incrementCompletedSessions() }
        }

        pruneOlderRecords(relativeTo: max(cappedEnd, referenceDate ?? cappedEnd), calendar: calendar)
    }

    mutating func recordBlockedAttempt(domain: String, at date: Date, calendar: Calendar = .current) {
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return }
        updateRecord(forKey: Self.dayKey(for: date, calendar: calendar)) {
            $0.recordBlockedAttempt(domain: normalized)
        }
        pruneOlderRecords(relativeTo: date, calendar: calendar)
    }

    // Starts counting saved time at the first blocked attempt. Later attempts during the same block add no time.
    mutating func beginBlockedSpan(
        domain: String,
        source: BlockSource,
        at date: Date,
        until blockEnd: Date,
        calendar: Calendar = .current
    ) {
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return }
        settleBlockedSpans(at: date, calendar: calendar)
        if let existing = openBlockedSpans[normalized] {
            if existing.source == source, existing.until == blockEnd { return }
            // Another block took over this website. End the earlier span so no second counts twice.
            closeBlockedSpan(for: normalized, at: date, calendar: calendar)
            pruneOlderRecords(relativeTo: date, calendar: calendar)
        }
        let span = BlockedSpan(since: date, until: blockEnd, source: source)
        guard span.isValid, openBlockedSpans.count < DailyStatisticsRecord.maxDomainsPerDay else { return }
        openBlockedSpans[normalized] = span
    }

    // Ends the spans of a block that lifted before its planned end, such as an unlock or a break.
    @discardableResult
    mutating func endBlockedSpans(
        source: BlockSource,
        domain: String? = nil,
        at date: Date,
        pruningRelativeTo referenceDate: Date? = nil,
        calendar: Calendar = .current
    ) -> Bool {
        let normalizedDomain: String?
        if let domain {
            guard let clean = DomainMatcher.normalizeRule(domain) else { return false }
            normalizedDomain = clean
        } else {
            normalizedDomain = nil
        }

        let keys = openBlockedSpans
            .filter { key, span in span.source == source && (normalizedDomain == nil || key == normalizedDomain) }
            .map(\.key)
        guard !keys.isEmpty else { return false }
        for key in keys {
            closeBlockedSpan(for: key, at: date, calendar: calendar)
        }
        pruneOlderRecords(relativeTo: max(date, referenceDate ?? date), calendar: calendar)
        return true
    }

    // Ends every span whose block ran out by the given date, at the moment it ran out.
    @discardableResult
    mutating func settleBlockedSpans(at date: Date, calendar: Calendar = .current) -> Bool {
        let keys = openBlockedSpans.filter { $0.value.until <= date }.map(\.key)
        guard !keys.isEmpty else { return false }
        for key in keys {
            closeBlockedSpan(for: key, at: date, calendar: calendar)
        }
        pruneOlderRecords(relativeTo: date, calendar: calendar)
        return true
    }

    mutating func recordFrictionSave(at date: Date, calendar: Calendar = .current) {
        updateRecord(forKey: Self.dayKey(for: date, calendar: calendar)) { $0.recordFrictionSave() }
        pruneOlderRecords(relativeTo: date, calendar: calendar)
    }

    func summary(
        for timeframe: StatisticsTimeframe,
        asOf date: Date,
        activeSessionStart: Date? = nil,
        activeSessionEnd: Date? = nil,
        clockFormat: StatisticsClockFormat = .defaultFormat,
        calendar: Calendar = .current
    ) -> StatisticsSummary {
        // Build a working copy that includes any in-progress session elapsed seconds and live saved time.
        var working = self
        if let activeSessionStart {
            let effectiveEnd = activeSessionEnd.map { min(date, $0) } ?? date
            let isCompleted = activeSessionEnd.map { date >= $0 } ?? false
            if effectiveEnd > activeSessionStart {
                working.recordFocusSession(
                    from: activeSessionStart,
                    to: effectiveEnd,
                    completed: isCompleted,
                    pruningRelativeTo: date,
                    calendar: calendar
                )
            }
        }
        for key in working.openBlockedSpans.keys {
            working.closeBlockedSpan(for: key, at: date, calendar: calendar)
        }

        let todayStart = calendar.startOfDay(for: date)
        let days = timeframe.dayCount
        let currentDates = Self.trailingDates(endingAt: todayStart, count: days, calendar: calendar)

        var totalFocus: TimeInterval = 0
        var completedSessions = 0
        var frictionSaves = 0
        var domainCounts: [String: Int] = [:]
        var domainSavedSeconds: [String: TimeInterval] = [:]

        for day in currentDates {
            guard let record = working.dailyRecords[Self.dayKey(for: day, calendar: calendar)] else { continue }
            totalFocus += record.focusedSeconds
            completedSessions += record.completedSessions
            frictionSaves += record.frictionSaves
            for (domain, count) in record.blockedAttemptsByDomain {
                domainCounts[domain, default: 0] += count
            }
            for (domain, saved) in record.savedSecondsByDomain {
                domainSavedSeconds[domain, default: 0] += saved
            }
        }

        var focusTrendPercent: Int?
        if timeframe != .today, let priorEnd = calendar.date(byAdding: .day, value: -days, to: todayStart) {
            let priorFocus = Self.trailingDates(endingAt: priorEnd, count: days, calendar: calendar).reduce(0.0) {
                $0 + (working.dailyRecords[Self.dayKey(for: $1, calendar: calendar)]?.focusedSeconds ?? 0)
            }
            if priorFocus >= 60 {
                focusTrendPercent = Int((((totalFocus - priorFocus) / priorFocus) * 100).rounded())
            }
        }

        let totalBlocks = domainCounts.values.reduce(0, +)
        let sortedDomains = domainCounts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        let maxAttempts = sortedDomains.first?.value ?? 0
        let topBlocked = sortedDomains.prefix(8).map { domain, attempts in
            BlockedWebsiteStat(
                domain: domain,
                attempts: attempts,
                savedSeconds: domainSavedSeconds[domain] ?? 0,
                relativeShare: maxAttempts > 0 ? Double(attempts) / Double(maxAttempts) : 0
            )
        }

        return StatisticsSummary(
            timeframe: timeframe,
            totalFocusSeconds: totalFocus,
            completedSessions: completedSessions,
            focusTrendPercent: focusTrendPercent,
            totalBlockedAttempts: totalBlocks,
            distinctBlockedWebsites: domainCounts.count,
            frictionSaves: frictionSaves,
            bars: Self.buildBars(
                timeframe: timeframe,
                dates: currentDates,
                records: working.dailyRecords,
                clockFormat: clockFormat,
                calendar: calendar
            ),
            topBlockedWebsites: topBlocked
        )
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    static func formatFocusDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0m" }
        let capped = min(seconds, TimeInterval(maxRetainedDays) * DailyStatisticsRecord.maxDailyFocusSeconds)
        let totalMinutes = max(0, Int((capped / 60).rounded(.down)))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    static func formatSavedDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 1 else { return "0s" }
        return seconds < 60 ? "\(Int(seconds))s" : formatFocusDuration(seconds)
    }

    static func formatBarHours(_ hours: Double) -> String {
        guard hours.isFinite, hours > 0 else { return "0h" }
        return hours < 0.1 ? "<0.1h" : String(format: "%.1fh", min(hours, 24))
    }

    private mutating func updateRecord(forKey key: String, _ mutate: (inout DailyStatisticsRecord) -> Void) {
        var record = dailyRecords[key] ?? DailyStatisticsRecord()
        mutate(&record)
        dailyRecords[key] = record
    }

    private mutating func pruneOlderRecords(relativeTo date: Date, calendar: Calendar) {
        let todayStart = calendar.startOfDay(for: date)
        guard
            let cutoff = calendar.date(byAdding: .day, value: -(Self.maxRetainedDays - 1), to: todayStart),
            let maxAllowed = calendar.date(byAdding: .day, value: 1, to: todayStart)
        else {
            return
        }
        let cutoffKey = Self.dayKey(for: cutoff, calendar: calendar)
        let maxAllowedKey = Self.dayKey(for: maxAllowed, calendar: calendar)
        dailyRecords = Self.boundRecordCount(
            dailyRecords.filter { $0.key >= cutoffKey && $0.key <= maxAllowedKey }
        )
    }

    // Adds the span to saved time, split at midnight so each day keeps its own share.
    private mutating func closeBlockedSpan(for domain: String, at date: Date, calendar: Calendar) {
        guard let span = openBlockedSpans.removeValue(forKey: domain) else { return }
        let end = min(date, span.until)
        var cursor = span.since
        var iterations = 0
        let maxIterations = FocusDuration.maximumHours / 24 + 3

        while cursor < end && iterations < maxIterations {
            iterations += 1
            let segmentEnd = min(end, calendar.dateInterval(of: .day, for: cursor)?.end ?? end)
            let segmentSeconds = segmentEnd.timeIntervalSince(cursor)
            guard segmentSeconds > 0 else { break }
            updateRecord(forKey: Self.dayKey(for: cursor, calendar: calendar)) {
                $0.recordSavedTime(domain: domain, seconds: segmentSeconds)
            }
            cursor = segmentEnd
        }
    }

    private static func trailingDates(endingAt endDayStart: Date, count: Int, calendar: Calendar) -> [Date] {
        guard count > 0 else { return [] }
        return (0 ..< count).compactMap { calendar.date(byAdding: .day, value: -(count - 1 - $0), to: endDayStart) }
    }

    private static func buildBars(
        timeframe: StatisticsTimeframe,
        dates: [Date],
        records: [String: DailyStatisticsRecord],
        clockFormat: StatisticsClockFormat,
        calendar: Calendar
    ) -> [FocusChartBar] {
        if timeframe == .today {
            let record = dates.last.flatMap { records[dayKey(for: $0, calendar: calendar)] }
            let labels = clockFormat.todayBucketLabels
            let ranges = clockFormat.todayBucketRangeLabels
            let hours: [Double] = (0 ..< 6).map { bucket in
                let startHour = bucket * 4
                let seconds = (startHour ..< (startHour + 4)).reduce(0.0) { $0 + (record?.focusedSecondsByHour[$1] ?? 0) }
                return seconds / 3_600.0
            }
            let maxHours = hours.max() ?? 0
            let peakIndex = maxHours > 0 ? hours.firstIndex(of: maxHours) : nil
            return hours.enumerated().map { idx, value in
                FocusChartBar(
                    id: "bucket-\(idx)",
                    axisLabel: labels[idx],
                    tooltipLabel: ranges[idx],
                    valueLabel: formatBarHours(value),
                    hours: value,
                    isPeak: idx == peakIndex,
                    showsAxisLabel: true
                )
            }
        }

        let keys = dates.map { dayKey(for: $0, calendar: calendar) }
        let hours = keys.map { (records[$0]?.focusedSeconds ?? 0) / 3_600.0 }
        let maxHours = hours.max() ?? 0
        let peakIndex = maxHours > 0 ? hours.lastIndex(of: maxHours) : nil
        let weekdaySymbols = calendar.shortWeekdaySymbols
        let lastIndex = max(0, dates.count - 1)

        return dates.enumerated().map { idx, day in
            let key = keys[idx]
            let axisLabel: String
            let tooltipLabel: String
            let showsAxisLabel: Bool
            if timeframe == .sevenDays {
                let weekday = calendar.component(.weekday, from: day)
                axisLabel = (1 ... weekdaySymbols.count).contains(weekday) ? weekdaySymbols[weekday - 1] : ""
                tooltipLabel = axisLabel
                showsAxisLabel = true
            } else {
                axisLabel = "\(calendar.component(.day, from: day))"
                tooltipLabel = key
                showsAxisLabel = idx == 0 || idx == lastIndex || (idx % 7 == 0 && lastIndex - idx >= 3)
            }
            return FocusChartBar(
                id: key,
                axisLabel: axisLabel,
                tooltipLabel: tooltipLabel,
                valueLabel: formatBarHours(hours[idx]),
                hours: hours[idx],
                isPeak: idx == peakIndex,
                showsAxisLabel: showsAxisLabel
            )
        }
    }

    private static func sanitizeKeys(_ raw: [String: DailyStatisticsRecord]) -> [String: DailyStatisticsRecord] {
        boundRecordCount(raw.filter { isValidDayKey($0.key) })
    }

    private static func sanitizeSpans(_ raw: [String: BlockedSpan]) -> [String: BlockedSpan] {
        var clean: [String: BlockedSpan] = [:]
        for (domain, span) in raw.sorted(by: { $0.key < $1.key }) where span.isValid {
            guard
                let normalized = DomainMatcher.normalizeRule(domain),
                clean[normalized] == nil,
                clean.count < DailyStatisticsRecord.maxDomainsPerDay
            else {
                continue
            }
            clean[normalized] = span
        }
        return clean
    }

    private static func boundRecordCount(_ records: [String: DailyStatisticsRecord]) -> [String: DailyStatisticsRecord] {
        guard records.count > maxRetainedDays else { return records }
        let mostRecentKeys = records.keys.sorted().suffix(maxRetainedDays)
        return Dictionary(uniqueKeysWithValues: mostRecentKeys.compactMap { key in
            records[key].map { (key, $0) }
        })
    }

    private static let validationCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.gmt
        return calendar
    }()

    private static func isValidDayKey(_ key: String) -> Bool {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), (1970 ... 9999).contains(year),
              let month = Int(parts[1]), (1 ... 12).contains(month),
              let day = Int(parts[2]), (1 ... 31).contains(day),
              let date = validationCalendar.date(from: DateComponents(year: year, month: month, day: day))
        else {
            return false
        }
        let verified = validationCalendar.dateComponents([.year, .month, .day], from: date)
        return verified.year == year && verified.month == month && verified.day == day
    }
}
