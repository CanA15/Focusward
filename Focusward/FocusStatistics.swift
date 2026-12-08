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

    var todayBucketAxisLabels: [String] {
        switch self {
        case .twelveHour: ["12 AM–4 AM", "4 AM–8 AM", "8 AM–12 PM", "12 PM–4 PM", "4 PM–8 PM", "8 PM–12 AM"]
        case .twentyFourHour:
            ["00:00–04:00", "04:00–08:00", "08:00–12:00", "12:00–16:00", "16:00–20:00", "20:00–24:00"]
        }
    }

    var todayBucketRangeLabels: [String] {
        todayBucketAxisLabels.map { $0.replacingOccurrences(of: "–", with: " – ") }
    }
}

struct FocusChartBar: Equatable, Identifiable, Sendable {
    let id: String
    let axisLabel: String
    let tooltipLabel: String
    let valueLabel: String
    let seconds: TimeInterval
    let isPeak: Bool
    let showsAxisLabel: Bool

    var hours: Double { seconds / 3_600.0 }
}

struct BlockedWebsiteStat: Equatable, Identifiable, Sendable {
    let domain: String
    let attempts: Int
    let shareOfTotal: Double
    let percentLabel: String

    var id: String { domain }
}

struct StatisticsSummary: Equatable, Sendable {
    let timeframe: StatisticsTimeframe
    let dateRangeLabel: String
    let totalFocusSeconds: TimeInterval
    let completedSessions: Int
    let hasActiveSession: Bool
    let focusTrendPercent: Int?
    let totalBlockedAttempts: Int
    let distinctBlockedWebsites: Int
    let frictionSaves: Int
    let bars: [FocusChartBar]
    let topBlockedWebsites: [BlockedWebsiteStat]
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
    var frictionSaves: Int

    init(
        focusedSeconds: TimeInterval = 0,
        focusedSecondsByHour: [Int: TimeInterval] = [:],
        completedSessions: Int = 0,
        blockedAttemptsByDomain: [String: Int] = [:],
        frictionSaves: Int = 0
    ) {
        self.focusedSeconds = Self.clampFocusSeconds(focusedSeconds, max: Self.maxDailyFocusSeconds)
        self.focusedSecondsByHour = Self.sanitizeHourly(focusedSecondsByHour)
        self.completedSessions = Self.clampCount(completedSessions)
        self.blockedAttemptsByDomain = Self.sanitizeDomains(blockedAttemptsByDomain)
        self.frictionSaves = Self.clampCount(frictionSaves)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            focusedSeconds: try c.decodeIfPresent(TimeInterval.self, forKey: .focusedSeconds) ?? 0,
            focusedSecondsByHour: try c.decodeIfPresent([Int: TimeInterval].self, forKey: .focusedSecondsByHour) ?? [:],
            completedSessions: try c.decodeIfPresent(Int.self, forKey: .completedSessions) ?? 0,
            blockedAttemptsByDomain: try c.decodeIfPresent([String: Int].self, forKey: .blockedAttemptsByDomain) ?? [:],
            frictionSaves: try c.decodeIfPresent(Int.self, forKey: .frictionSaves) ?? 0
        )
    }

    mutating func addFocusSeconds(_ seconds: TimeInterval, hour: Int) {
        guard seconds.isFinite, seconds > 0 else { return }
        focusedSeconds = Self.clampFocusSeconds(focusedSeconds + seconds, max: Self.maxDailyFocusSeconds)
        if (0..<24).contains(hour) {
            let current = focusedSecondsByHour[hour] ?? 0
            focusedSecondsByHour[hour] = Self.clampFocusSeconds(current + seconds, max: Self.maxHourlyFocusSeconds)
        }
    }

    mutating func incrementCompletedSessions() {
        completedSessions = Self.clampCount(completedSessions + 1)
    }

    mutating func recordBlockedAttempt(domain: String) {
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return }
        if let existing = blockedAttemptsByDomain[normalized] {
            blockedAttemptsByDomain[normalized] = Self.clampCount(existing + 1)
        } else if blockedAttemptsByDomain.count < Self.maxDomainsPerDay {
            blockedAttemptsByDomain[normalized] = 1
        }
    }

    mutating func recordFrictionSave() {
        frictionSaves = Self.clampCount(frictionSaves + 1)
    }

    private static func clampFocusSeconds(_ value: TimeInterval, max upper: TimeInterval) -> TimeInterval {
        value.isFinite && value > 0 ? min(value, upper) : 0
    }

    private static func clampCount(_ value: Int) -> Int {
        min(max(value, 0), maxCount)
    }

    private static func sanitizeHourly(_ raw: [Int: TimeInterval]) -> [Int: TimeInterval] {
        raw.reduce(into: [:]) { result, entry in
            guard (0..<24).contains(entry.key) else { return }
            let clamped = clampFocusSeconds(entry.value, max: maxHourlyFocusSeconds)
            if clamped > 0 { result[entry.key] = clamped }
        }
    }

    private static func sanitizeDomains(_ raw: [String: Int]) -> [String: Int] {
        var normalized: [String: Int] = [:]
        for (domain, value) in raw {
            guard let clean = DomainMatcher.normalizeRule(domain) else { continue }
            let clamped = clampCount(value)
            guard clamped > 0 else { continue }
            normalized[clean] = clampCount((normalized[clean] ?? 0) + clamped)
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
    static let maxSessionSeconds = TimeInterval(FocusDuration.maximumMinutes * 60)
    static let minimumTrendPriorSeconds: TimeInterval = 30 * 60

    private(set) var dailyRecords: [String: DailyStatisticsRecord]

    init(dailyRecords: [String: DailyStatisticsRecord] = [:]) {
        self.dailyRecords = Self.sanitizeKeys(dailyRecords)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([String: DailyStatisticsRecord].self, forKey: .dailyRecords) ?? [:]
        dailyRecords = Self.sanitizeKeys(raw)
    }

    // Pauses are periods inside the session when the Mac slept. They count as neither focus time nor hours.
    mutating func recordFocusSession(
        from start: Date,
        to end: Date,
        completed: Bool,
        excluding pauses: [DateInterval] = [],
        pruningRelativeTo referenceDate: Date? = nil,
        calendar: Calendar = .current
    ) {
        let duration = end.timeIntervalSince(start)
        guard duration.isFinite, duration > 0 else { return }

        // Cap any single recorded session to FocusDuration.maximumMinutes for defense-in-depth.
        let cappedEnd = min(end, start.addingTimeInterval(Self.maxSessionSeconds))
        var lastSegmentDayKey: String?
        for segment in Self.awakeSegments(from: start, to: cappedEnd, excluding: pauses) {
            if let dayKey = addFocusTime(from: segment.start, to: segment.end, calendar: calendar) {
                lastSegmentDayKey = dayKey
            }
        }

        if completed, let completionDayKey = lastSegmentDayKey {
            updateRecord(forKey: completionDayKey) { $0.incrementCompletedSessions() }
        }

        pruneOlderRecords(relativeTo: max(cappedEnd, referenceDate ?? cappedEnd), calendar: calendar)
    }

    static func awakeSeconds(from start: Date, to end: Date, excluding pauses: [DateInterval]) -> TimeInterval {
        awakeSegments(from: start, to: end, excluding: pauses).reduce(0) { $0 + $1.duration }
    }

    private mutating func addFocusTime(from start: Date, to end: Date, calendar: Calendar) -> String? {
        var cursor = start
        var iterations = 0
        let maxIterations = FocusDuration.maximumHours + 4
        var lastDayKey: String?

        while cursor < end && iterations < maxIterations {
            iterations += 1
            let dayKey = Self.dayKey(for: cursor, calendar: calendar)
            let hour = calendar.component(.hour, from: cursor)
            let nextHour = calendar.dateInterval(of: .hour, for: cursor)?.end ?? cursor.addingTimeInterval(3_600)
            let segmentEnd = min(end, nextHour)
            let segmentSeconds = segmentEnd.timeIntervalSince(cursor)
            guard segmentSeconds > 0 else { break }

            updateRecord(forKey: dayKey) { $0.addFocusSeconds(segmentSeconds, hour: hour) }
            lastDayKey = dayKey
            cursor = segmentEnd
        }
        return lastDayKey
    }

    private static func awakeSegments(from start: Date, to end: Date, excluding pauses: [DateInterval])
        -> [DateInterval]
    {
        guard end > start else { return [] }
        var segments: [DateInterval] = []
        var cursor = start
        for pause in pauses.sorted(by: { $0.start < $1.start }) {
            let pauseStart = max(pause.start, start)
            let pauseEnd = min(pause.end, end)
            guard pauseEnd > pauseStart, pauseEnd > cursor else { continue }
            if pauseStart > cursor { segments.append(DateInterval(start: cursor, end: pauseStart)) }
            cursor = max(cursor, pauseEnd)
        }
        if end > cursor { segments.append(DateInterval(start: cursor, end: end)) }
        return segments
    }

    mutating func recordBlockedAttempt(domain: String, at date: Date, calendar: Calendar = .current) {
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return }
        updateRecord(forKey: Self.dayKey(for: date, calendar: calendar)) {
            $0.recordBlockedAttempt(domain: normalized)
        }
        pruneOlderRecords(relativeTo: date, calendar: calendar)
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
        activeSessionPauses: [DateInterval] = [],
        clockFormat: StatisticsClockFormat = .defaultFormat,
        calendar: Calendar = .current
    ) -> StatisticsSummary {
        let (working, hasActiveSession) = snapshotIncludingLiveActivity(
            asOf: date,
            activeSessionStart: activeSessionStart,
            activeSessionEnd: activeSessionEnd,
            activeSessionPauses: activeSessionPauses,
            calendar: calendar
        )

        let todayStart = calendar.startOfDay(for: date)
        let currentDates = Self.trailingDates(endingAt: todayStart, count: timeframe.dayCount, calendar: calendar)

        var totalFocus: TimeInterval = 0
        var completedSessions = 0
        var frictionSaves = 0
        var domainCounts: [String: Int] = [:]

        for day in currentDates {
            guard let record = working.dailyRecords[Self.dayKey(for: day, calendar: calendar)] else { continue }
            totalFocus += record.focusedSeconds
            completedSessions += record.completedSessions
            frictionSaves += record.frictionSaves
            for (domain, count) in record.blockedAttemptsByDomain {
                domainCounts[domain, default: 0] += count
            }
        }

        let totalBlocks = domainCounts.values.reduce(0, +)
        return StatisticsSummary(
            timeframe: timeframe,
            dateRangeLabel: Self.dateRangeLabel(for: timeframe, dates: currentDates, calendar: calendar),
            totalFocusSeconds: totalFocus,
            completedSessions: completedSessions,
            hasActiveSession: hasActiveSession,
            focusTrendPercent: Self.focusTrendPercent(
                timeframe: timeframe,
                currentFocus: totalFocus,
                asOf: date,
                todayStart: todayStart,
                records: working.dailyRecords,
                calendar: calendar
            ),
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
            topBlockedWebsites: Self.topBlockedWebsites(counts: domainCounts, totalBlocks: totalBlocks)
        )
    }

    private func snapshotIncludingLiveActivity(
        asOf date: Date,
        activeSessionStart: Date?,
        activeSessionEnd: Date?,
        activeSessionPauses: [DateInterval],
        calendar: Calendar
    ) -> (statistics: FocusStatistics, hasActiveSession: Bool) {
        // Build a working copy that includes any in-progress session elapsed seconds.
        var working = self
        var hasActiveSession = false
        if let activeSessionStart {
            let effectiveEnd = activeSessionEnd.map { min(date, $0) } ?? date
            let isCompleted = activeSessionEnd.map { date >= $0 } ?? false
            hasActiveSession = !isCompleted && date >= activeSessionStart
            if effectiveEnd > activeSessionStart {
                working.recordFocusSession(
                    from: activeSessionStart,
                    to: effectiveEnd,
                    completed: isCompleted,
                    excluding: activeSessionPauses,
                    pruningRelativeTo: date,
                    calendar: calendar
                )
            }
        }
        return (working, hasActiveSession)
    }

    private static func focusTrendPercent(
        timeframe: StatisticsTimeframe,
        currentFocus: TimeInterval,
        asOf date: Date,
        todayStart: Date,
        records: [String: DailyStatisticsRecord],
        calendar: Calendar
    ) -> Int? {
        let days = timeframe.dayCount
        guard timeframe != .today, let priorEnd = calendar.date(byAdding: .day, value: -days, to: todayStart) else {
            return nil
        }
        let dayLength =
            calendar.dateInterval(of: .day, for: date)?.duration ?? DailyStatisticsRecord.maxDailyFocusSeconds
        let elapsedFraction = dayLength > 0 ? min(max(date.timeIntervalSince(todayStart) / dayLength, 0), 1) : 1
        let priorDates = trailingDates(endingAt: priorEnd, count: days, calendar: calendar)
        let priorFocus = priorDates.enumerated().reduce(0.0) { total, entry in
            let seconds = records[dayKey(for: entry.element, calendar: calendar)]?.focusedSeconds ?? 0
            return total + (entry.offset == priorDates.count - 1 ? seconds * elapsedFraction : seconds)
        }
        guard priorFocus >= minimumTrendPriorSeconds else { return nil }
        return Int((((currentFocus - priorFocus) / priorFocus) * 100).rounded())
    }

    private static func topBlockedWebsites(counts: [String: Int], totalBlocks: Int) -> [BlockedWebsiteStat] {
        let sortedDomains = counts.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
        return sortedDomains.prefix(8).map { domain, attempts in
            let share = totalBlocks > 0 ? Double(attempts) / Double(totalBlocks) : 0
            return BlockedWebsiteStat(
                domain: domain,
                attempts: attempts,
                shareOfTotal: share,
                percentLabel: formatPercentShare(share)
            )
        }
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    static func formatFocusDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0m" }
        let capped = min(seconds, TimeInterval(maxRetainedDays) * DailyStatisticsRecord.maxDailyFocusSeconds)
        let totalSeconds = Int(capped.rounded())
        guard totalSeconds > 0 else { return "<1s" }

        let hours = totalSeconds / 3_600
        let minutes = (totalSeconds % 3_600) / 60
        let remainderSeconds = totalSeconds % 60

        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        if minutes > 0 {
            return remainderSeconds > 0 ? "\(minutes)m \(remainderSeconds)s" : "\(minutes)m"
        }
        return "\(remainderSeconds)s"
    }

    static func formatPercentShare(_ share: Double) -> String {
        guard share.isFinite, share > 0 else { return "0%" }
        let clamped = min(share, 1)
        let percent = Int((clamped * 100).rounded())
        if percent == 0 { return "<1%" }
        return clamped < 1 ? "\(min(percent, 99))%" : "100%"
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

    private static func trailingDates(endingAt endDayStart: Date, count: Int, calendar: Calendar) -> [Date] {
        guard count > 0 else { return [] }
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: -(count - 1 - $0), to: endDayStart) }
    }
}

// MARK: - Chart & Key Helpers

extension FocusStatistics {
    private static func buildBars(
        timeframe: StatisticsTimeframe,
        dates: [Date],
        records: [String: DailyStatisticsRecord],
        clockFormat: StatisticsClockFormat,
        calendar: Calendar
    ) -> [FocusChartBar] {
        if timeframe == .today {
            return buildTodayBars(dates: dates, records: records, clockFormat: clockFormat, calendar: calendar)
        }
        return buildDailyBars(timeframe: timeframe, dates: dates, records: records, calendar: calendar)
    }

    private static func buildTodayBars(
        dates: [Date],
        records: [String: DailyStatisticsRecord],
        clockFormat: StatisticsClockFormat,
        calendar: Calendar
    ) -> [FocusChartBar] {
        let record = dates.last.flatMap { records[dayKey(for: $0, calendar: calendar)] }
        let labels = clockFormat.todayBucketAxisLabels
        let ranges = clockFormat.todayBucketRangeLabels
        let bucketSeconds: [TimeInterval] = (0..<6).map { bucket in
            let startHour = bucket * 4
            return (startHour..<(startHour + 4)).reduce(0.0) { $0 + (record?.focusedSecondsByHour[$1] ?? 0) }
        }
        let maxSeconds = bucketSeconds.max() ?? 0
        let peakIndex = maxSeconds > 0 ? bucketSeconds.firstIndex(of: maxSeconds) : nil
        return bucketSeconds.enumerated().map { idx, seconds in
            FocusChartBar(
                id: "bucket-\(idx)",
                axisLabel: labels[idx],
                tooltipLabel: ranges[idx],
                valueLabel: formatFocusDuration(seconds),
                seconds: seconds,
                isPeak: idx == peakIndex,
                showsAxisLabel: true
            )
        }
    }

    private static func buildDailyBars(
        timeframe: StatisticsTimeframe,
        dates: [Date],
        records: [String: DailyStatisticsRecord],
        calendar: Calendar
    ) -> [FocusChartBar] {
        let keys = dates.map { dayKey(for: $0, calendar: calendar) }
        let daySeconds = keys.map { records[$0]?.focusedSeconds ?? 0 }
        let maxSeconds = daySeconds.max() ?? 0
        let peakIndex = maxSeconds > 0 ? daySeconds.lastIndex(of: maxSeconds) : nil
        let localized = calendarWithLocale(calendar)
        let lastIndex = max(0, dates.count - 1)

        return dates.enumerated().map { idx, day in
            let seconds = daySeconds[idx]
            let monthDay = shortMonthDay(for: day, calendar: localized)
            let axisLabel: String
            let tooltipLabel: String
            let showsAxisLabel: Bool
            if timeframe == .sevenDays {
                let weekday = shortWeekday(for: day, calendar: localized)
                axisLabel = weekday
                tooltipLabel = weekday.isEmpty ? monthDay : "\(weekday), \(monthDay)"
                showsAxisLabel = true
            } else {
                axisLabel = monthDay
                tooltipLabel = monthDay
                showsAxisLabel = idx == 0 || idx == lastIndex || (idx % 7 == 0 && lastIndex - idx >= 3)
            }
            return FocusChartBar(
                id: keys[idx],
                axisLabel: axisLabel,
                tooltipLabel: tooltipLabel,
                valueLabel: formatFocusDuration(seconds),
                seconds: seconds,
                isPeak: idx == peakIndex,
                showsAxisLabel: showsAxisLabel
            )
        }
    }

    private static func dateRangeLabel(
        for timeframe: StatisticsTimeframe,
        dates: [Date],
        calendar: Calendar
    ) -> String {
        guard let first = dates.first, let last = dates.last else { return "" }
        let localized = calendarWithLocale(calendar)
        let endLabel = shortMonthDay(for: last, calendar: localized)
        if timeframe == .today {
            let weekday = shortWeekday(for: last, calendar: localized)
            return weekday.isEmpty ? endLabel : "\(weekday), \(endLabel)"
        }
        return "\(shortMonthDay(for: first, calendar: localized)) – \(endLabel)"
    }

    private static func calendarWithLocale(_ calendar: Calendar) -> Calendar {
        guard calendar.locale?.identifier.isEmpty != false else { return calendar }
        var localized = calendar
        localized.locale = Locale(identifier: "en_US_POSIX")
        return localized
    }

    private static func shortWeekday(for date: Date, calendar: Calendar) -> String {
        let symbols = calendar.shortWeekdaySymbols
        let weekday = calendar.component(.weekday, from: date)
        return (1...symbols.count).contains(weekday) ? symbols[weekday - 1] : ""
    }

    private static func shortMonthDay(for date: Date, calendar: Calendar) -> String {
        let symbols = calendar.shortMonthSymbols
        let month = calendar.component(.month, from: date)
        let day = calendar.component(.day, from: date)
        guard (1...symbols.count).contains(month) else { return "\(day)" }
        return "\(symbols[month - 1]) \(day)"
    }

    private static func sanitizeKeys(_ raw: [String: DailyStatisticsRecord]) -> [String: DailyStatisticsRecord] {
        boundRecordCount(raw.filter { isValidDayKey($0.key) })
    }

    private static func boundRecordCount(_ records: [String: DailyStatisticsRecord]) -> [String: DailyStatisticsRecord]
    {
        guard records.count > maxRetainedDays else { return records }
        let mostRecentKeys = records.keys.sorted().suffix(maxRetainedDays)
        return Dictionary(
            uniqueKeysWithValues: mostRecentKeys.compactMap { key in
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
            let year = Int(parts[0]), (1970...9999).contains(year),
            let month = Int(parts[1]), (1...12).contains(month),
            let day = Int(parts[2]), (1...31).contains(day),
            let date = validationCalendar.date(from: DateComponents(year: year, month: month, day: day))
        else {
            return false
        }
        let verified = validationCalendar.dateComponents([.year, .month, .day], from: date)
        return verified.year == year && verified.month == month && verified.day == day
    }
}
