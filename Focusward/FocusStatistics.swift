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

    /// The start of an hour, such as "1 PM" or "13:00". Hour 24 is the midnight that ends the day.
    func hourLabel(_ hour: Int) -> String {
        switch self {
        case .twelveHour:
            let wrapped = hour % 24
            let display = wrapped % 12 == 0 ? 12 : wrapped % 12
            return "\(display) \(wrapped < 12 ? "AM" : "PM")"
        case .twentyFourHour:
            return String(format: "%02d:00", hour)
        }
    }

    func hourRangeLabel(_ hour: Int) -> String {
        "\(hourLabel(hour)) – \(hourLabel(hour + 1))"
    }
}

/// One bar of the Statistics chart: a day, or an hour of today, with the time on each listed website.
struct WebsiteChartBar: Equatable, Identifiable, Sendable {
    let id: String
    let axisLabel: String
    let tooltipLabel: String
    let showsAxisLabel: Bool
    let secondsByDomain: [String: TimeInterval]
    /// Today, or the current hour: still counting.
    let isPartial: Bool
    /// A later hour of today.
    let isFuture: Bool

    var totalSeconds: TimeInterval { secondsByDomain.values.reduce(0, +) }

    func seconds(for domain: String?) -> TimeInterval {
        guard let domain else { return totalSeconds }
        return secondsByDomain[domain] ?? 0
    }
}

struct WebsiteUsage: Equatable, Identifiable, Sendable {
    let domain: String
    let seconds: TimeInterval
    let visits: Int
    /// This website's part of all time on websites in the timeframe.
    let share: Double

    var id: String { domain }
}

struct StatisticsSummary: Equatable, Sendable {
    let timeframe: StatisticsTimeframe
    let dateRangeLabel: String
    let totalSeconds: TimeInterval
    let trendPercent: Int?
    let dailyAverageSeconds: TimeInterval
    let totalBlockedAttempts: Int
    let distinctBlockedWebsites: Int
    let bars: [WebsiteChartBar]
    /// The busiest finished day or hour; today and the current hour are still counting, so they never peak.
    let peakBarID: String?
    /// Most time first.
    let websites: [WebsiteUsage]

    var peakBar: WebsiteChartBar? { peakBarID.flatMap { id in bars.first { $0.id == id } } }
}

struct DailyStatisticsRecord: Codable, Equatable, Sendable {
    static let maxHourlySeconds: TimeInterval = 3_600
    static let maxCount = 1_000_000
    static let maxDomainsPerDay = 200

    /// Seconds on each listed website, by hour of the day (0–23).
    private(set) var websiteSecondsByHour: [String: [Int: TimeInterval]]
    private(set) var websiteVisits: [String: Int]
    private(set) var blockedAttemptsByDomain: [String: Int]

    init(
        websiteSecondsByHour: [String: [Int: TimeInterval]] = [:],
        websiteVisits: [String: Int] = [:],
        blockedAttemptsByDomain: [String: Int] = [:]
    ) {
        self.websiteSecondsByHour = Self.sanitizeWebsiteSeconds(websiteSecondsByHour)
        self.websiteVisits = Self.sanitizeCounts(websiteVisits)
        self.blockedAttemptsByDomain = Self.sanitizeCounts(blockedAttemptsByDomain)
    }

    // Records from earlier versions also hold Block Session time and hold-to-unlock counts. Those are ignored and
    // dropped on the next save; blocked visits carry over.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            websiteSecondsByHour: try c.decodeIfPresent(
                [String: [Int: TimeInterval]].self, forKey: .websiteSecondsByHour) ?? [:],
            websiteVisits: try c.decodeIfPresent([String: Int].self, forKey: .websiteVisits) ?? [:],
            blockedAttemptsByDomain: try c.decodeIfPresent([String: Int].self, forKey: .blockedAttemptsByDomain) ?? [:]
        )
    }

    var websiteSecondsByDomain: [String: TimeInterval] {
        websiteSecondsByHour.mapValues { $0.values.reduce(0, +) }
    }

    var totalWebsiteSeconds: TimeInterval {
        websiteSecondsByHour.values.reduce(0) { $0 + $1.values.reduce(0, +) }
    }

    func websiteSeconds(inHour hour: Int) -> [String: TimeInterval] {
        websiteSecondsByHour.compactMapValues { $0[hour] }
    }

    mutating func addWebsiteSeconds(_ seconds: TimeInterval, domain: String, hour: Int) {
        guard seconds.isFinite, seconds > 0, (0..<24).contains(hour),
            websiteSecondsByHour[domain] != nil || websiteSecondsByHour.count < Self.maxDomainsPerDay
        else {
            return
        }
        let current = websiteSecondsByHour[domain]?[hour] ?? 0
        websiteSecondsByHour[domain, default: [:]][hour] = min(current + seconds, Self.maxHourlySeconds)
    }

    mutating func recordWebsiteVisit(domain: String) {
        Self.increment(&websiteVisits, domain: domain)
    }

    mutating func recordBlockedAttempt(domain: String) {
        Self.increment(&blockedAttemptsByDomain, domain: domain)
    }

    private static func increment(_ counts: inout [String: Int], domain: String) {
        if let existing = counts[domain] {
            counts[domain] = clampCount(existing + 1)
        } else if counts.count < maxDomainsPerDay {
            counts[domain] = 1
        }
    }

    private static func clampCount(_ value: Int) -> Int {
        min(max(value, 0), maxCount)
    }

    private static func sanitizeWebsiteSeconds(_ raw: [String: [Int: TimeInterval]]) -> [String: [Int: TimeInterval]] {
        var normalized: [String: [Int: TimeInterval]] = [:]
        for (domain, hours) in raw {
            guard let clean = DomainMatcher.normalizeRule(domain) else { continue }
            for (hour, seconds) in hours where (0..<24).contains(hour) && seconds.isFinite && seconds > 0 {
                let merged = (normalized[clean]?[hour] ?? 0) + seconds
                normalized[clean, default: [:]][hour] = min(merged, maxHourlySeconds)
            }
        }
        guard normalized.count > maxDomainsPerDay else { return normalized }
        let kept = normalized.mapValues { $0.values.reduce(0, +) }
            .sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }
            .prefix(maxDomainsPerDay)
            .map(\.key)
        return normalized.filter { kept.contains($0.key) }
    }

    private static func sanitizeCounts(_ raw: [String: Int]) -> [String: Int] {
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
    static let minimumTrendPriorSeconds: TimeInterval = 30 * 60
    /// One recording never credits more than an hour, however far apart its dates are.
    static let maxRecordedSpan: TimeInterval = 3_600

    private(set) var dailyRecords: [String: DailyStatisticsRecord]

    init(dailyRecords: [String: DailyStatisticsRecord] = [:]) {
        self.dailyRecords = Self.sanitizeKeys(dailyRecords)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent([String: DailyStatisticsRecord].self, forKey: .dailyRecords) ?? [:]
        dailyRecords = Self.sanitizeKeys(raw)
    }

    /// Adds time on a website, split at each hour so the Today chart and day totals stay exact.
    mutating func recordWebsiteTime(domain: String, from start: Date, to end: Date, calendar: Calendar = .current) {
        guard let normalized = DomainMatcher.normalizeRule(domain), end > start else { return }
        let cappedEnd = min(end, start.addingTimeInterval(Self.maxRecordedSpan))
        var cursor = start
        while cursor < cappedEnd {
            let hourEnd = calendar.dateInterval(of: .hour, for: cursor)?.end ?? cursor.addingTimeInterval(3_600)
            let segmentEnd = min(cappedEnd, hourEnd)
            let seconds = segmentEnd.timeIntervalSince(cursor)
            guard seconds > 0 else { break }
            let hour = calendar.component(.hour, from: cursor)
            updateRecord(forKey: Self.dayKey(for: cursor, calendar: calendar)) {
                $0.addWebsiteSeconds(seconds, domain: normalized, hour: hour)
            }
            cursor = segmentEnd
        }
        pruneOlderRecords(relativeTo: cappedEnd, calendar: calendar)
    }

    mutating func recordWebsiteVisit(domain: String, at date: Date, calendar: Calendar = .current) {
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return }
        updateRecord(forKey: Self.dayKey(for: date, calendar: calendar)) { $0.recordWebsiteVisit(domain: normalized) }
        pruneOlderRecords(relativeTo: date, calendar: calendar)
    }

    mutating func recordBlockedAttempt(domain: String, at date: Date, calendar: Calendar = .current) {
        guard let normalized = DomainMatcher.normalizeRule(domain) else { return }
        updateRecord(forKey: Self.dayKey(for: date, calendar: calendar)) {
            $0.recordBlockedAttempt(domain: normalized)
        }
        pruneOlderRecords(relativeTo: date, calendar: calendar)
    }

    func summary(
        for timeframe: StatisticsTimeframe,
        asOf date: Date,
        clockFormat: StatisticsClockFormat = .defaultFormat,
        calendar: Calendar = .current
    ) -> StatisticsSummary {
        let todayStart = calendar.startOfDay(for: date)
        let dates = Self.trailingDates(endingAt: todayStart, count: timeframe.dayCount, calendar: calendar)
        let records = dates.compactMap { dailyRecords[Self.dayKey(for: $0, calendar: calendar)] }

        var secondsByDomain: [String: TimeInterval] = [:]
        var visitsByDomain: [String: Int] = [:]
        var blockedByDomain: [String: Int] = [:]
        for record in records {
            secondsByDomain.merge(record.websiteSecondsByDomain, uniquingKeysWith: +)
            visitsByDomain.merge(record.websiteVisits, uniquingKeysWith: +)
            blockedByDomain.merge(record.blockedAttemptsByDomain, uniquingKeysWith: +)
        }

        let totalSeconds = secondsByDomain.values.reduce(0, +)
        let websites = Set(secondsByDomain.keys).union(visitsByDomain.keys)
            .map { domain in
                let seconds = secondsByDomain[domain] ?? 0
                return WebsiteUsage(
                    domain: domain,
                    seconds: seconds,
                    visits: visitsByDomain[domain] ?? 0,
                    share: totalSeconds > 0 ? seconds / totalSeconds : 0
                )
            }
            .sorted {
                if $0.seconds != $1.seconds { return $0.seconds > $1.seconds }
                if $0.visits != $1.visits { return $0.visits > $1.visits }
                return $0.domain < $1.domain
            }

        let bars =
            timeframe == .today
            ? hourlyBars(asOf: date, todayStart: todayStart, clockFormat: clockFormat, calendar: calendar)
            : dailyBars(for: timeframe, dates: dates, calendar: calendar)
        let averageDays = timeframe == .today ? StatisticsTimeframe.sevenDays.dayCount : timeframe.dayCount

        return StatisticsSummary(
            timeframe: timeframe,
            dateRangeLabel: Self.dateRangeLabel(for: timeframe, dates: dates, calendar: calendar),
            totalSeconds: totalSeconds,
            trendPercent: trendPercent(
                timeframe: timeframe,
                currentSeconds: totalSeconds,
                asOf: date,
                todayStart: todayStart,
                calendar: calendar
            ),
            dailyAverageSeconds: dailyAverageSeconds(
                days: averageDays, asOf: date, todayStart: todayStart, calendar: calendar),
            totalBlockedAttempts: blockedByDomain.values.reduce(0, +),
            distinctBlockedWebsites: blockedByDomain.count,
            bars: bars,
            peakBarID: Self.peakBarID(in: bars, preferringLatest: timeframe != .today),
            websites: websites
        )
    }

    /// The prior window's last day counts only as far into the day as today has gone, so a morning check compares
    /// like with like.
    private func trendPercent(
        timeframe: StatisticsTimeframe,
        currentSeconds: TimeInterval,
        asOf date: Date,
        todayStart: Date,
        calendar: Calendar
    ) -> Int? {
        let days = timeframe.dayCount
        guard timeframe != .today, let priorEnd = calendar.date(byAdding: .day, value: -days, to: todayStart) else {
            return nil
        }
        let elapsed = Self.elapsedFractionOfDay(asOf: date, todayStart: todayStart, calendar: calendar)
        let priorDates = Self.trailingDates(endingAt: priorEnd, count: days, calendar: calendar)
        let priorSeconds = priorDates.enumerated().reduce(0.0) { total, entry in
            let seconds = dailyRecords[Self.dayKey(for: entry.element, calendar: calendar)]?.totalWebsiteSeconds ?? 0
            return total + (entry.offset == priorDates.count - 1 ? seconds * elapsed : seconds)
        }
        guard priorSeconds >= Self.minimumTrendPriorSeconds else { return nil }
        return Int((((currentSeconds - priorSeconds) / priorSeconds) * 100).rounded())
    }

    /// Today counts as the part of a day that has passed, so an unfinished day doesn't pull the average down.
    private func dailyAverageSeconds(days: Int, asOf date: Date, todayStart: Date, calendar: Calendar)
        -> TimeInterval
    {
        let dates = Self.trailingDates(endingAt: todayStart, count: days, calendar: calendar)
        let total = dates.reduce(0.0) {
            $0 + (dailyRecords[Self.dayKey(for: $1, calendar: calendar)]?.totalWebsiteSeconds ?? 0)
        }
        let elapsedDays =
            Double(max(0, days - 1)) + Self.elapsedFractionOfDay(asOf: date, todayStart: todayStart, calendar: calendar)
        return elapsedDays > 0 ? total / elapsedDays : 0
    }

    static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    /// Whole minutes for time on websites, such as "45m" or "2h 6m"; under a minute reads "<1m".
    static func formatWebsiteDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0m" }
        let capped = min(seconds, TimeInterval(maxRetainedDays) * 86_400)
        let totalMinutes = Int((capped / 60).rounded())
        guard totalMinutes > 0 else { return "<1m" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 { return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h" }
        return "\(minutes)m"
    }

    /// Seconds-level duration for the live Block Session readout, such as "45s", "19m 30s", or "1h 2m".
    static func formatFocusDuration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "0m" }
        let capped = min(seconds, TimeInterval(maxRetainedDays) * 86_400)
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

    // Seconds the Mac was awake between two dates, leaving out sleep. Used for the live Block Session readout.
    static func awakeSeconds(from start: Date, to end: Date, excluding pauses: [DateInterval]) -> TimeInterval {
        guard end > start else { return 0 }
        var awake: TimeInterval = 0
        var cursor = start
        for pause in pauses.sorted(by: { $0.start < $1.start }) {
            let pauseStart = max(pause.start, start)
            let pauseEnd = min(pause.end, end)
            guard pauseEnd > pauseStart, pauseEnd > cursor else { continue }
            if pauseStart > cursor { awake += pauseStart.timeIntervalSince(cursor) }
            cursor = max(cursor, pauseEnd)
        }
        if end > cursor { awake += end.timeIntervalSince(cursor) }
        return awake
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

    private static func elapsedFractionOfDay(asOf date: Date, todayStart: Date, calendar: Calendar) -> Double {
        let dayLength = calendar.dateInterval(of: .day, for: date)?.duration ?? 86_400
        return dayLength > 0 ? min(max(date.timeIntervalSince(todayStart) / dayLength, 0), 1) : 1
    }
}

// MARK: - Chart & Key Helpers

extension FocusStatistics {
    private func hourlyBars(
        asOf date: Date,
        todayStart: Date,
        clockFormat: StatisticsClockFormat,
        calendar: Calendar
    ) -> [WebsiteChartBar] {
        let record = dailyRecords[Self.dayKey(for: todayStart, calendar: calendar)]
        let currentHour = calendar.component(.hour, from: date)
        return (0..<24).map { hour in
            WebsiteChartBar(
                id: "hour-\(hour)",
                axisLabel: clockFormat.hourLabel(hour),
                tooltipLabel: clockFormat.hourRangeLabel(hour),
                showsAxisLabel: hour % 6 == 0,
                secondsByDomain: record?.websiteSeconds(inHour: hour) ?? [:],
                isPartial: hour == currentHour,
                isFuture: hour > currentHour
            )
        }
    }

    private func dailyBars(
        for timeframe: StatisticsTimeframe,
        dates: [Date],
        calendar: Calendar
    ) -> [WebsiteChartBar] {
        let localized = Self.calendarWithLocale(calendar)
        let lastIndex = max(0, dates.count - 1)

        return dates.enumerated().map { idx, day in
            let key = Self.dayKey(for: day, calendar: calendar)
            let monthDay = Self.shortMonthDay(for: day, calendar: localized)
            let weekday = Self.shortWeekday(for: day, calendar: localized)
            let isToday = idx == lastIndex
            let axisLabel: String
            let tooltipLabel: String
            if isToday {
                axisLabel = "Today"
                tooltipLabel = "Today, \(monthDay)"
            } else if timeframe == .sevenDays {
                axisLabel = weekday
                tooltipLabel = weekday.isEmpty ? monthDay : "\(weekday), \(monthDay)"
            } else {
                axisLabel = monthDay
                tooltipLabel = monthDay
            }
            return WebsiteChartBar(
                id: key,
                axisLabel: axisLabel,
                tooltipLabel: tooltipLabel,
                showsAxisLabel: timeframe == .sevenDays
                    || idx == 0 || idx == lastIndex || (idx % 7 == 0 && lastIndex - idx >= 3),
                secondsByDomain: dailyRecords[key]?.websiteSecondsByDomain ?? [:],
                isPartial: isToday,
                isFuture: false
            )
        }
    }

    private static func peakBarID(in bars: [WebsiteChartBar], preferringLatest: Bool) -> String? {
        let finished = bars.filter { !$0.isPartial && !$0.isFuture && $0.totalSeconds > 0 }
        guard let most = finished.map(\.totalSeconds).max() else { return nil }
        let peaks = finished.filter { $0.totalSeconds == most }
        return (preferringLatest ? peaks.last : peaks.first)?.id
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
