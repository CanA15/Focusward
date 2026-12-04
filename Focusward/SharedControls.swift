import AppKit
import SwiftUI

struct BrandMarkImage: View {
    var size: CGFloat = 16

    @MainActor
    private static let bundledImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "FocuswardLogo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let image = Self.bundledImage {
            Image(nsImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Formatting

func countdownText(seconds: Int) -> String {
    let clamped = max(0, seconds)
    let days = clamped / 86_400
    let hours = (clamped % 86_400) / 3_600
    let minutes = (clamped % 3_600) / 60
    let remainder = clamped % 60

    if days > 0 {
        return String(format: "%dd %02d:%02d:%02d", days, hours, minutes, remainder)
    }
    if hours > 0 {
        return String(format: "%d:%02d:%02d", hours, minutes, remainder)
    }
    return String(format: "%02d:%02d", minutes, remainder)
}

func endText(for end: Date) -> String {
    Calendar.current.isDateInToday(end)
        ? "Ends at \(end.formatted(date: .omitted, time: .shortened))"
        : "Ends \(end.formatted(date: .abbreviated, time: .shortened))"
}

func shortTimeText(for date: Date) -> String {
    date.formatted(date: .omitted, time: .shortened)
}

func countText(_ count: Int, singular: String) -> String {
    "\(count) \(singular)\(count == 1 ? "" : "s")"
}
