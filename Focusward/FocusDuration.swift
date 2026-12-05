import Foundation

enum DurationOption: Hashable {
    case preset(Int)
    case custom
}

enum UnlockFrictionDelay: Int, CaseIterable, Codable, Identifiable, Sendable {
    case fifteen = 15
    case thirty = 30
    case sixty = 60

    static let defaultDelay: UnlockFrictionDelay = .fifteen

    var id: Int { rawValue }
    var seconds: TimeInterval { TimeInterval(rawValue) }
}

struct SessionSite: Codable, Equatable, Identifiable, Sendable {
    let domain: String
    var isBlocked: Bool

    var id: String { domain }
}

enum FocusDuration {
    static let presets = [25, 45, 90, 120]
    static let defaultMinutes = 45
    static let maximumHours = 720
    static let maximumMinutes = maximumHours * 60

    static func totalMinutes(hours: Int, minutes: Int) -> Int {
        let safeHours = min(max(hours, 0), maximumHours)
        let safeMinutes = safeHours == maximumHours ? 0 : min(max(minutes, 0), 59)
        return (safeHours * 60) + safeMinutes
    }

    static func components(totalMinutes: Int) -> (hours: Int, minutes: Int) {
        let clamped = min(max(totalMinutes, 0), maximumMinutes)
        return (clamped / 60, clamped % 60)
    }
}

// MARK: - Formatting

func countdownText(seconds: Int) -> String {
    let clamped = max(0, seconds)
    let days = clamped / 86_400
    let hours = (clamped % 86_400) / 3_600
    let minutes = (clamped % 3_600) / 60
    let remainder = clamped % 60

    if days > 0 { return String(format: "%dd %02d:%02d:%02d", days, hours, minutes, remainder) }
    if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, remainder) }
    return String(format: "%02d:%02d", minutes, remainder)
}

func countText(_ count: Int, singular: String) -> String {
    "\(count) \(singular)\(count == 1 ? "" : "s")"
}

/// Compact duration such as "45m", "1h 30m", or "2h".
func shortDurationText(minutes: Int) -> String {
    let c = FocusDuration.components(totalMinutes: max(0, minutes))
    if c.hours > 0 && c.minutes > 0 { return "\(c.hours)h \(c.minutes)m" }
    return c.hours > 0 ? "\(c.hours)h" : "\(c.minutes)m"
}

/// Clock time for today, or date and time when the moment falls on another day.
func untilText(for date: Date) -> String {
    date.formatted(
        date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated,
        time: .shortened
    )
}
