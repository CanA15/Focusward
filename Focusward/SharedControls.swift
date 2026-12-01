import AppKit
import SwiftUI

enum FocuswardPalette {
    static let canvas = adaptiveColor(light: (0.949, 0.949, 0.949, 1), dark: (0.067, 0.067, 0.067, 1))
    static let sidebar = adaptiveColor(light: (0.918, 0.918, 0.918, 1), dark: (0.043, 0.043, 0.043, 1))
    static let ink = adaptiveColor(light: (0.004, 0.004, 0.004, 1), dark: (0.949, 0.949, 0.949, 1))
    static let muted = adaptiveColor(light: (0.420, 0.420, 0.420, 1), dark: (0.541, 0.541, 0.541, 1))
    static let faint = adaptiveColor(light: (0.004, 0.004, 0.004, 0.34), dark: (0.949, 0.949, 0.949, 0.32))
    static let rule = adaptiveColor(light: (0.004, 0.004, 0.004, 0.11), dark: (0.949, 0.949, 0.949, 0.12))
    static let track = adaptiveColor(light: (0.004, 0.004, 0.004, 0.12), dark: (0.949, 0.949, 0.949, 0.14))
    static let buttonBackground = adaptiveColor(light: (0.004, 0.004, 0.004, 1), dark: (0.949, 0.949, 0.949, 1))
    static let buttonForeground = adaptiveColor(light: (0.949, 0.949, 0.949, 1), dark: (0.043, 0.043, 0.043, 1))
    static let activeDot = adaptiveColor(light: (0.082, 0.502, 0.239, 1), dark: (0.188, 0.820, 0.345, 1))
    static let danger = adaptiveColor(light: (0.725, 0.110, 0.110, 1), dark: (1.000, 0.271, 0.227, 1))

    private static func adaptiveColor(
        light: (CGFloat, CGFloat, CGFloat, CGFloat),
        dark: (CGFloat, CGFloat, CGFloat, CGFloat)
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let c = isDark ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: c.3)
        })
    }
}

struct HairlineRule: View {
    var body: some View {
        Rectangle()
            .fill(FocuswardPalette.rule)
            .frame(height: 1)
    }
}

struct HairlineProgressBar: View {
    let progress: Double
    var fill: Color = FocuswardPalette.ink
    var height: CGFloat = 1.5

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(FocuswardPalette.track)
                Rectangle()
                    .fill(fill)
                    .frame(width: proxy.size.width * clamped)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct MinimalToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? FocuswardPalette.ink : FocuswardPalette.track)
                .frame(width: 34, height: 20)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? FocuswardPalette.canvas : FocuswardPalette.muted)
                        .frame(width: 16, height: 16)
                        .padding(2)
                }
                .animation(.snappy(duration: 0.2), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

struct ConfirmHoldAlertSheet<Message: View>: View {
    private enum Step {
        case confirm
        case hold
    }

    @Environment(\.dismiss) private var dismiss
    let confirmTitle: String
    let holdTitle: String
    let holdButtonTitle: String
    let cancelTitle: String
    @ViewBuilder let message: () -> Message
    let onConfirm: () -> Void
    @State private var step = Step.confirm

    init(
        confirmTitle: String,
        holdTitle: String,
        holdButtonTitle: String,
        cancelTitle: String,
        @ViewBuilder message: @escaping () -> Message,
        onConfirm: @escaping () -> Void
    ) {
        self.confirmTitle = confirmTitle
        self.holdTitle = holdTitle
        self.holdButtonTitle = holdButtonTitle
        self.cancelTitle = cancelTitle
        self.message = message
        self.onConfirm = onConfirm
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(step == .confirm ? confirmTitle : holdTitle)
                .font(.system(size: 18, weight: .medium))
                .tracking(-0.3)
                .foregroundStyle(FocuswardPalette.ink)
            message()
                .font(.system(size: 13))
                .foregroundStyle(FocuswardPalette.muted)
                .padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)

            HairlineRule()
                .padding(.vertical, 20)

            actions
        }
        .padding(24)
        .frame(width: 360)
        .background(FocuswardPalette.canvas)
    }

    @ViewBuilder
    private var actions: some View {
        switch step {
        case .confirm:
            HStack {
                Button(cancelTitle, role: .cancel) { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(FocuswardPalette.muted)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button {
                    step = .hold
                } label: {
                    Text("Continue")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(FocuswardPalette.buttonForeground)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(FocuswardPalette.buttonBackground, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        case .hold:
            VStack(alignment: .leading, spacing: 12) {
                HoldToConfirmButton(title: holdButtonTitle, tint: FocuswardPalette.danger) {
                    onConfirm()
                    dismiss()
                }
                Text(HoldToConfirmButton.instruction)
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button(cancelTitle, role: .cancel) { dismiss() }
                        .buttonStyle(.plain)
                        .font(.system(size: 13))
                        .foregroundStyle(FocuswardPalette.muted)
                        .keyboardShortcut(.cancelAction)
                }
                .padding(.top, 4)
            }
        }
    }
}

// A long press has no keyboard equivalent. See docs/ARCHITECTURE.md.
struct HoldToConfirmButton: View {
    static let duration: TimeInterval = 5
    static let instruction = "Hold the button for \(Int(duration)) seconds. If you release it early, the progress resets."

    let title: String
    let tint: Color
    var foreground: Color = .white
    let action: () -> Void
    @State private var pressStart: Date?

    init(title: String, tint: Color, foreground: Color = .white, action: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.foreground = foreground
        self.action = action
    }

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .overlay(alignment: .trailing) {
                if let pressStart {
                    TimelineView(.periodic(from: pressStart, by: 0.1)) { context in
                        Text("\(secondsLeft(since: pressStart, at: context.date)) s")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(foreground.opacity(0.8))
                    }
                    .padding(.trailing, 14)
                }
            }
            .background {
                Capsule()
                    .fill(tint)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(.black.opacity(0.28))
                            .scaleEffect(x: pressStart == nil ? 0 : 1, anchor: .leading)
                            // Only the fill animates. Text changes at once.
                            .animation(
                                pressStart == nil ? .easeOut(duration: 0.2) : .linear(duration: Self.duration),
                                value: pressStart
                            )
                    }
                    .clipShape(Capsule())
            }
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: Self.duration, maximumDistance: 40) {
                action()
            } onPressingChanged: { pressing in
                pressStart = pressing ? Date() : nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityHint("Press and hold for \(Int(Self.duration)) seconds.")
            .accessibilityAddTraits(.isButton)
    }

    private func secondsLeft(since pressStart: Date, at date: Date) -> Int {
        max(1, Int((Self.duration - date.timeIntervalSince(pressStart)).rounded(.up)))
    }
}

struct WebsiteRow: View {
    let domain: String
    let isLocked: Bool
    let onRemove: () -> Void

    init(domain: String, isLocked: Bool, onRemove: @escaping () -> Void) {
        self.domain = domain
        self.isLocked = isLocked
        self.onRemove = onRemove
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(domain)
                .font(.system(size: 13))
                .tracking(-0.2)
                .foregroundStyle(FocuswardPalette.ink)
                .textSelection(.enabled)
            Spacer()
            if isLocked {
                Text("Locked")
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.faint)
            } else {
                RemoveButton(domain: domain, action: onRemove)
            }
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .contextMenu {
            if !isLocked {
                Button("Remove \(domain)", role: .destructive, action: onRemove)
            }
        }
    }
}

struct AddWebsiteRow<Accessory: View>: View {
    @Binding var text: String
    let accessibilityLabel: String
    let onAdd: () -> Void
    @ViewBuilder let accessory: Accessory

    private var canAdd: Bool {
        DomainMatcher.normalizeRule(text) != nil
    }

    var body: some View {
        HStack(spacing: 12) {
            TextField(accessibilityLabel, text: $text, prompt: Text("Add a website, such as youtube.com"))
                .font(.system(size: 13))
                .tracking(-0.2)
                .foregroundStyle(FocuswardPalette.ink)
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit {
                    if canAdd { onAdd() }
                }
            accessory
            Button("Add →", action: onAdd)
                .buttonStyle(.plain)
                .font(.system(size: 12, weight: canAdd ? .medium : .regular))
                .foregroundStyle(canAdd ? FocuswardPalette.ink : FocuswardPalette.faint)
                .disabled(!canAdd)
        }
        .padding(.vertical, 9)
    }
}

extension AddWebsiteRow where Accessory == EmptyView {
    init(text: Binding<String>, accessibilityLabel: String, onAdd: @escaping () -> Void) {
        self.init(text: text, accessibilityLabel: accessibilityLabel, onAdd: onAdd) { EmptyView() }
    }
}

struct RemoveButton: View {
    let domain: String
    let action: () -> Void
    @State private var isHovered = false

    init(domain: String, action: @escaping () -> Void) {
        self.domain = domain
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isHovered ? FocuswardPalette.ink : FocuswardPalette.faint)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel("Remove \(domain)")
        .help("Remove \(domain)")
    }
}

struct NumberStepper: View {
    let title: String
    let unit: String
    let value: Int
    let range: ClosedRange<Int>
    let step: Int
    var isEnabled = true
    let onChange: (Int) -> Void

    private var valueBinding: Binding<Int> {
        Binding(
            get: { value },
            set: { newValue in
                // A text field writes its value back when it gains focus. Ignore unchanged values.
                let clamped = min(max(newValue, range.lowerBound), range.upperBound)
                guard clamped != value else { return }
                onChange(clamped)
            }
        )
    }

    var body: some View {
        HStack(spacing: 4) {
            TextField(title, value: valueBinding, format: .number)
                .labelsHidden()
                .textFieldStyle(.plain)
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(FocuswardPalette.ink)
                .multilineTextAlignment(.trailing)
                .frame(width: 36)
                .padding(.bottom, 1)
                .overlay(alignment: .bottom) { HairlineRule() }
            Text(unit)
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
            Stepper(title, value: valueBinding, in: range, step: step)
                .labelsHidden()
                .controlSize(.small)
        }
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

// MARK: - Formatting

func countdownText(seconds: Int) -> String {
    let days = seconds / 86_400
    let hours = (seconds % 86_400) / 3_600
    let minutes = (seconds % 3_600) / 60
    let remainder = seconds % 60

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
