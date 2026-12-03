import AppKit
import SwiftUI

enum FocuswardPalette {
    // Translucent smoked/frosted monochrome glass palette inspired by translucent pane glass.
    static let canvas = adaptiveColor(light: (0.945, 0.950, 0.960, 0.24), dark: (0.055, 0.055, 0.065, 0.34))
    static let sidebarCanvas = adaptiveColor(light: (0.880, 0.885, 0.900, 0.32), dark: (0.025, 0.025, 0.033, 0.44))
    static let card = adaptiveColor(light: (1.000, 1.000, 1.000, 0.26), dark: (1.000, 1.000, 1.000, 0.055))
    private static let cardBorderTop = adaptiveColor(light: (0.000, 0.000, 0.000, 0.17), dark: (1.000, 1.000, 1.000, 0.18))
    private static let cardBorderBottom = adaptiveColor(light: (0.000, 0.000, 0.000, 0.09), dark: (1.000, 1.000, 1.000, 0.08))
    private static let sidebarBorderTop = adaptiveColor(light: (0.000, 0.000, 0.000, 0.21), dark: (1.000, 1.000, 1.000, 0.22))
    private static let sidebarBorderBottom = adaptiveColor(light: (0.000, 0.000, 0.000, 0.11), dark: (1.000, 1.000, 1.000, 0.10))
    static let cardShadow = adaptiveColor(light: (0.000, 0.000, 0.000, 0.07), dark: (0.000, 0.000, 0.000, 0.30))
    static let segmentTrack = adaptiveColor(light: (0.000, 0.000, 0.000, 0.065), dark: (1.000, 1.000, 1.000, 0.065))
    static let segmentSelected = adaptiveColor(light: (1.000, 1.000, 1.000, 0.62), dark: (1.000, 1.000, 1.000, 0.14))
    static let segmentShadow = adaptiveColor(light: (0.000, 0.000, 0.000, 0.09), dark: (0.000, 0.000, 0.000, 0.28))
    static let pillBackground = adaptiveColor(light: (0.000, 0.000, 0.000, 0.070), dark: (1.000, 1.000, 1.000, 0.085))
    static let rowHover = adaptiveColor(light: (0.000, 0.000, 0.000, 0.050), dark: (1.000, 1.000, 1.000, 0.060))
    static let navSelected = adaptiveColor(light: (0.000, 0.000, 0.000, 0.085), dark: (1.000, 1.000, 1.000, 0.100))

    static let ink = adaptiveColor(light: (0.067, 0.067, 0.075, 1), dark: (0.961, 0.961, 0.969, 1))
    static let muted = adaptiveColor(light: (0.315, 0.315, 0.340, 1), dark: (0.620, 0.620, 0.645, 1))
    static let faint = adaptiveColor(light: (0.000, 0.000, 0.000, 0.36), dark: (1.000, 1.000, 1.000, 0.36))
    static let rule = adaptiveColor(light: (0.000, 0.000, 0.000, 0.10), dark: (1.000, 1.000, 1.000, 0.10))
    static let track = adaptiveColor(light: (0.000, 0.000, 0.000, 0.11), dark: (1.000, 1.000, 1.000, 0.12))

    static let buttonBackground = adaptiveColor(light: (0.325, 0.330, 0.350, 1), dark: (0.961, 0.961, 0.969, 1))
    static let buttonForeground = adaptiveColor(light: (1.000, 1.000, 1.000, 1), dark: (0.051, 0.051, 0.059, 1))
    static let buttonShadow = adaptiveColor(light: (0.000, 0.000, 0.000, 0.16), dark: (0.000, 0.000, 0.000, 0.45))
    static let progressFill = buttonBackground

    static let activeDot = adaptiveColor(light: (0.082, 0.502, 0.239, 1), dark: (0.188, 0.820, 0.345, 1))
    static let activeDotGlow = adaptiveColor(light: (0.082, 0.502, 0.239, 0.20), dark: (0.188, 0.820, 0.345, 0.48))
    static let danger = adaptiveColor(light: (0.765, 0.118, 0.149, 1), dark: (1.000, 0.271, 0.227, 1))

    static var cardBorderGradient: LinearGradient {
        LinearGradient(
            colors: [cardBorderTop, cardBorderBottom],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    static var sidebarBorderGradient: LinearGradient {
        LinearGradient(
            colors: [sidebarBorderTop, sidebarBorderBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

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

struct GlassCanvasBackground: View {
    var tint: Color = FocuswardPalette.canvas

    var body: some View {
        ZStack {
            VisualEffectBlur(material: .sidebar, blendingMode: .behindWindow)
            tint
        }
        .ignoresSafeArea()
    }
}

private struct VisualEffectBlur: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
    }
}

struct SurfaceCard<Content: View>: View {
    var cornerRadius: CGFloat = 15
    var horizontalPadding: CGFloat = 22
    var verticalPadding: CGFloat = 20
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(FocuswardPalette.card)
                    .overlay {
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .strokeBorder(FocuswardPalette.cardBorderGradient, lineWidth: 1)
                    }
                    .shadow(color: FocuswardPalette.cardShadow, radius: 14, y: 6)
            }
    }
}

struct StableWeightText: View {
    let text: String
    let size: CGFloat
    let weight: Font.Weight
    var maxWeight: Font.Weight = .medium
    var tracking: CGFloat = 0
    var monospacedDigit: Bool = false
    var alignment: Alignment = .leading
    var allowsTextSelection: Bool = false

    private func font(weight: Font.Weight) -> Font {
        let base = Font.system(size: size, weight: weight)
        return monospacedDigit ? base.monospacedDigit() : base
    }

    var body: some View {
        ZStack(alignment: alignment) {
            Text(text)
                .font(font(weight: maxWeight))
                .tracking(tracking)
                .hidden()
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if allowsTextSelection {
                Text(text)
                    .font(font(weight: weight))
                    .tracking(tracking)
                    .textSelection(.enabled)
            } else {
                Text(text)
                    .font(font(weight: weight))
                    .tracking(tracking)
            }
        }
    }
}

struct StatusPill: View {
    let text: String
    let isActive: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isActive ? FocuswardPalette.activeDot : FocuswardPalette.faint)
                .frame(width: 6, height: 6)
                .shadow(color: isActive ? FocuswardPalette.activeDotGlow : .clear, radius: 3)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .foregroundStyle(isActive ? FocuswardPalette.ink : FocuswardPalette.muted)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(FocuswardPalette.pillBackground, in: Capsule())
    }
}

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

struct HairlineRule: View {
    var body: some View {
        Rectangle()
            .fill(FocuswardPalette.rule)
            .frame(height: 1)
    }
}

struct HairlineProgressBar: View {
    let progress: Double
    var fill: Color = FocuswardPalette.progressFill
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(FocuswardPalette.track)
                Capsule()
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
                .fill(configuration.isOn ? FocuswardPalette.buttonBackground : FocuswardPalette.track)
                .frame(width: 36, height: 21)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? FocuswardPalette.buttonForeground : FocuswardPalette.muted)
                        .frame(width: 17, height: 17)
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
    let holdDuration: TimeInterval
    @ViewBuilder let message: () -> Message
    let onConfirm: () -> Void
    @State private var step = Step.confirm

    init(
        confirmTitle: String,
        holdTitle: String,
        holdButtonTitle: String,
        cancelTitle: String,
        holdDuration: TimeInterval = HoldToConfirmButton.stopDuration,
        @ViewBuilder message: @escaping () -> Message,
        onConfirm: @escaping () -> Void
    ) {
        self.confirmTitle = confirmTitle
        self.holdTitle = holdTitle
        self.holdButtonTitle = holdButtonTitle
        self.cancelTitle = cancelTitle
        self.holdDuration = holdDuration
        self.message = message
        self.onConfirm = onConfirm
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(step == .confirm ? confirmTitle : holdTitle)
                .font(.system(size: 18, weight: .semibold))
                .tracking(-0.3)
                .foregroundStyle(FocuswardPalette.ink)
            message()
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(FocuswardPalette.muted)
                .padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 34, alignment: .topLeading)

            HairlineRule()
                .padding(.vertical, 20)

            actions
        }
        .padding(24)
        .frame(width: 372)
        .background(GlassCanvasBackground())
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
                        .shadow(color: FocuswardPalette.buttonShadow, radius: 8, y: 3)
                }
                .buttonStyle(.plain)
            }
        case .hold:
            VStack(alignment: .leading, spacing: 12) {
                HoldToConfirmButton(
                    title: holdButtonTitle,
                    tint: FocuswardPalette.danger,
                    duration: holdDuration
                ) {
                    onConfirm()
                    dismiss()
                }
                Text(HoldToConfirmButton.instruction(for: holdDuration))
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
    static let defaultDuration: TimeInterval = 5
    static let stopDuration: TimeInterval = 30

    static func instruction(for duration: TimeInterval) -> String {
        let seconds = max(1, Int(duration.rounded()))
        return "Hold the button for \(seconds) second\(seconds == 1 ? "" : "s"). If you release it early, the progress resets."
    }

    let title: String
    let tint: Color
    var foreground: Color = .white
    var duration: TimeInterval = defaultDuration
    let action: () -> Void
    @State private var pressStart: Date?

    init(
        title: String,
        tint: Color,
        foreground: Color = .white,
        duration: TimeInterval = defaultDuration,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.tint = tint
        self.foreground = foreground
        self.duration = duration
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
                                pressStart == nil ? .easeOut(duration: 0.2) : .linear(duration: duration),
                                value: pressStart
                            )
                    }
                    .clipShape(Capsule())
            }
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: duration, maximumDistance: 40) {
                action()
            } onPressingChanged: { pressing in
                pressStart = pressing ? Date() : nil
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityHint("Press and hold for \(max(1, Int(duration.rounded()))) seconds.")
            .accessibilityAddTraits(.isButton)
    }

    private func secondsLeft(since pressStart: Date, at date: Date) -> Int {
        max(1, Int((duration - date.timeIntervalSince(pressStart)).rounded(.up)))
    }
}

struct WebsiteRow: View {
    let domain: String
    let isLocked: Bool
    let onRemove: () -> Void
    @State private var isHovered = false

    init(domain: String, isLocked: Bool, onRemove: @escaping () -> Void) {
        self.domain = domain
        self.isLocked = isLocked
        self.onRemove = onRemove
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(domain)
                .font(.system(size: 13.5))
                .tracking(-0.15)
                .foregroundStyle(FocuswardPalette.ink)
                .textSelection(.enabled)
            Spacer()
            if isLocked {
                HStack(spacing: 4) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 9.5))
                    Text("Locked")
                        .font(.system(size: 11.5))
                }
                .foregroundStyle(FocuswardPalette.faint)
            } else {
                RemoveButton(domain: domain, action: onRemove)
            }
        }
        .frame(minHeight: 22)
        .padding(.horizontal, 8)
        .padding(.vertical, 9.5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? FocuswardPalette.rowHover : .clear)
        )
        .padding(.horizontal, -8)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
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
                .font(.system(size: 13.5))
                .tracking(-0.15)
                .foregroundStyle(FocuswardPalette.ink)
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit {
                    if canAdd { onAdd() }
                }
            accessory
            Button {
                onAdd()
            } label: {
                Text("Add →")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(canAdd ? FocuswardPalette.buttonForeground : FocuswardPalette.muted)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(canAdd ? FocuswardPalette.buttonBackground : FocuswardPalette.pillBackground)
                    )
            }
            .buttonStyle(.plain)
            .disabled(!canAdd)
        }
        .padding(.top, 10)
        .padding(.bottom, 2)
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
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(isHovered ? FocuswardPalette.pillBackground : .clear)
                )
                .contentShape(Circle())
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
