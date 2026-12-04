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

    var seconds: TimeInterval {
        TimeInterval(rawValue)
    }

    var label: String {
        "\(rawValue)s"
    }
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

    static func label(totalMinutes: Int) -> String {
        let components = components(totalMinutes: totalMinutes)
        guard components.hours > 0 else { return "\(components.minutes) min" }

        let days = components.hours / 24
        let hours = components.hours % 24
        var parts: [String] = []
        if days > 0 { parts.append(days == 1 ? "1 day" : "\(days) days") }
        if hours > 0 { parts.append(hours == 1 ? "1 hour" : "\(hours) hours") }
        if components.minutes > 0 { parts.append("\(components.minutes) min") }
        return parts.joined(separator: " ")
    }

    static func compactLabel(totalMinutes: Int) -> String {
        let components = components(totalMinutes: totalMinutes)
        guard components.hours > 0 else { return "\(components.minutes) min" }
        guard components.minutes > 0 else { return "\(components.hours) hr" }
        return "\(components.hours) hr \(components.minutes) min"
    }

    static func presetChipLabel(totalMinutes: Int) -> String {
        if totalMinutes < 120 {
            return "\(totalMinutes) min"
        }
        let components = components(totalMinutes: totalMinutes)
        if components.minutes == 0 {
            return components.hours == 1 ? "1 hr" : "\(components.hours) hrs"
        }
        return "\(components.hours)h \(components.minutes)m"
    }
}
