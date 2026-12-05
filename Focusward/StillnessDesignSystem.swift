import AppKit
import SwiftUI

// MARK: - Color Tokens

/// One accent (the app icon's blue), neutral surfaces, and red reserved for ending early and used-up limits.
enum StillnessColor {
    static let accent = adaptive(light: 0x1463FF, dark: 0x4D8DFF)
    static let accentSoft = adaptive(light: 0x1463FF, lightAlpha: 0.10, dark: 0x4D8DFF, darkAlpha: 0.18)
    static let onAccent = Color.white

    static let red = adaptive(light: 0xD92D20, dark: 0xFF6B61)
    static let redSoft = adaptive(light: 0xD92D20, lightAlpha: 0.09, dark: 0xFF6B61, darkAlpha: 0.15)
    static let redFill = adaptive(light: 0xD92D20, lightAlpha: 0.20, dark: 0xFF6B61, darkAlpha: 0.30)

    static let ink = adaptive(light: 0x1D1D1F, dark: 0xF5F5F7)
    static let ink2 = adaptive(light: 0x6E6E73, dark: 0xA1A1A6)
    static let ink3 = adaptive(light: 0xAEAEB2, dark: 0x5A5A5E)

    static let window = adaptive(light: 0xFFFFFF, dark: 0x1F1F21)
    static let canvas = adaptive(light: 0xF2F2F5, dark: 0x1A1A1C)
    static let group = adaptive(light: 0xFFFFFF, dark: 0x2A2A2D)
    static let segmentIndicator = adaptive(light: 0xFFFFFF, dark: 0x58585C)

    static let line = adaptive(light: 0x000000, lightAlpha: 0.085, dark: 0xFFFFFF, darkAlpha: 0.085)
    static let fill = adaptive(light: 0x000000, lightAlpha: 0.05, dark: 0xFFFFFF, darkAlpha: 0.075)
    static let fill2 = adaptive(light: 0x000000, lightAlpha: 0.10, dark: 0xFFFFFF, darkAlpha: 0.16)
    static let shadow = adaptive(light: 0x000000, lightAlpha: 0.06, dark: 0x000000, darkAlpha: 0.40)

    static let sidebarTint = adaptive(light: 0xE8E9EE, lightAlpha: 0.45, dark: 0x2C2C30, darkAlpha: 0.45)
    static let popoverTint = adaptive(light: 0xFFFFFF, lightAlpha: 0.55, dark: 0x1F1F21, darkAlpha: 0.55)

    private static func adaptive(
        light: UInt32,
        lightAlpha: CGFloat = 1,
        dark: UInt32,
        darkAlpha: CGFloat = 1
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: alpha)
        })
    }
}

// MARK: - Shape Radii

enum StillnessRadius {
    static let control: CGFloat = 7
    static let button: CGFloat = 8
    static let largeButton: CGFloat = 10
    static let group: CGFloat = 12
}

// MARK: - Typography (SF Pro; numbers always use tabular digits)

enum StillnessFont {
    static let pageTitle = Font.system(size: 22, weight: .bold)
    static let sheetTitle = Font.system(size: 15, weight: .semibold)
    static let clock = Font.system(size: 56, weight: .light).monospacedDigit()
    static let clockSmall = Font.system(size: 28, weight: .regular).monospacedDigit()
    static let metric = Font.system(size: 28, weight: .semibold).monospacedDigit()
    static let body = Font.system(size: 13, weight: .regular).monospacedDigit()
    static let bodyMedium = Font.system(size: 13, weight: .medium).monospacedDigit()
    static let bodySemibold = Font.system(size: 13, weight: .semibold).monospacedDigit()
    static let caption = Font.system(size: 12, weight: .regular).monospacedDigit()
    static let captionMedium = Font.system(size: 12, weight: .medium).monospacedDigit()
    static let captionSemibold = Font.system(size: 12, weight: .semibold).monospacedDigit()
    static let micro = Font.system(size: 11, weight: .regular).monospacedDigit()
    static let microSemibold = Font.system(size: 11, weight: .semibold).monospacedDigit()
}

// MARK: - Motion

/// Strong ease-out for anything entering or responding to the user; never used on per-second ticks.
enum StillnessMotion {
    static func easeOut(_ duration: Double) -> Animation {
        .timingCurve(0.23, 1, 0.32, 1, duration: duration)
    }

    static let press = easeOut(0.12)
    static let state = easeOut(0.22)
    static let fade = Animation.easeOut(duration: 0.15)
}

// MARK: - Native macOS Vibrancy Surfaces

struct VibrancyView: NSViewRepresentable {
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

struct StillnessSidebarBackdrop: View {
    var body: some View {
        ZStack {
            VibrancyView(material: .sidebar, blendingMode: .behindWindow)
            StillnessColor.sidebarTint
        }
        .ignoresSafeArea()
    }
}

struct StillnessPopoverBackdrop: View {
    var body: some View {
        ZStack {
            VibrancyView(material: .popover, blendingMode: .behindWindow)
            StillnessColor.popoverTint
        }
        .ignoresSafeArea()
    }
}

// MARK: - Layout Pieces

/// A grouped list or card surface: solid fill, hairline edge, one soft shadow.
struct StillnessGroup<Content: View>: View {
    var padding: CGFloat = 0
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: StillnessRadius.group, style: .continuous)
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background {
                shape
                    .fill(StillnessColor.group)
                    .shadow(color: StillnessColor.shadow, radius: 1, y: 1)
            }
            .overlay {
                shape.strokeBorder(StillnessColor.line, lineWidth: 0.5)
            }
    }
}

struct StillnessDivider: View {
    var leadingInset: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(StillnessColor.line)
            .frame(height: 1)
            .padding(.leading, leadingInset)
    }
}

struct StillnessPageHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(StillnessFont.pageTitle)
                    .tracking(-0.4)
                    .foregroundStyle(StillnessColor.ink)
                if let subtitle {
                    Text(subtitle)
                        .font(StillnessFont.body)
                        .foregroundStyle(StillnessColor.ink2)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
        .frame(minHeight: 30, alignment: .bottom)
    }
}

extension StillnessPageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

struct StillnessSectionLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack {
            Text(title)
            Spacer(minLength: 8)
            if let detail {
                Text(detail)
            }
        }
        .font(StillnessFont.captionSemibold)
        .foregroundStyle(StillnessColor.ink2)
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
    }
}

struct StillnessCaption: View {
    let text: String
    var isWarning: Bool = false

    var body: some View {
        Text(text)
            .font(StillnessFont.caption)
            .foregroundStyle(isWarning ? StillnessColor.red : StillnessColor.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }
}

/// Page scaffold shared by the three sections so headers and widths never shift between them.
struct StillnessPage<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                content()
            }
            .frame(maxWidth: 720, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 30)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Buttons

/// Pressed controls scale down slightly so every click gets an immediate, physical answer.
struct StillnessPressStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .animation(StillnessMotion.press, value: configuration.isPressed)
    }
}

struct StillnessButton: View {
    enum Kind {
        case primary
        case soft
        case neutral
    }

    enum Size {
        case large
        case regular
        case small
    }

    let title: String
    var icon: String? = nil
    var kind: Kind = .neutral
    var size: Size = .regular
    var isEnabled: Bool = true
    let action: () -> Void

    @State private var isHovered = false

    private var height: CGFloat {
        switch size {
        case .large: 38
        case .regular: 30
        case .small: 26
        }
    }

    private var horizontalPadding: CGFloat {
        switch size {
        case .large: 20
        case .regular: 14
        case .small: 10
        }
    }

    private var radius: CGFloat {
        switch size {
        case .large: StillnessRadius.largeButton
        case .regular: StillnessRadius.button
        case .small: StillnessRadius.control
        }
    }

    private var font: Font {
        switch size {
        case .large: Font.system(size: 14, weight: .semibold).monospacedDigit()
        case .regular: StillnessFont.bodyMedium
        case .small: StillnessFont.captionMedium
        }
    }

    private var background: Color {
        switch kind {
        case .primary: StillnessColor.accent
        case .soft: StillnessColor.accentSoft
        case .neutral: StillnessColor.fill
        }
    }

    private var foreground: Color {
        switch kind {
        case .primary: StillnessColor.onAccent
        case .soft: StillnessColor.accent
        case .neutral: StillnessColor.ink
        }
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Button(action: action) {
            HStack(spacing: 6) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: size == .large ? 12 : 10, weight: .bold))
                        .accessibilityHidden(true)
                }
                Text(title)
                    .lineLimit(1)
            }
            .font(font)
            .foregroundStyle(foreground)
            .padding(.horizontal, horizontalPadding)
            .frame(height: height)
            .background(background, in: shape)
            .overlay {
                // A light veil on hover keeps the hue intact instead of swapping to another color.
                shape.fill(Color.primary.opacity(isHovered && isEnabled ? 0.06 : 0))
            }
            .contentShape(shape)
        }
        .buttonStyle(StillnessPressStyle())
        .fixedSize()
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
    }
}

struct StillnessIconButton: View {
    let symbol: String
    let accessibilityLabel: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(StillnessColor.ink2)
                .frame(width: 24, height: 24)
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(StillnessPressStyle(scale: 0.92))
        .accessibilityLabel(accessibilityLabel)
        .help(accessibilityLabel)
    }
}

// MARK: - Switch, Segmented Control, Stepper

extension View {
    /// Native macOS switch, tinted with the app accent.
    func stillnessSwitch() -> some View {
        toggleStyle(.switch)
            .controlSize(.small)
            .tint(StillnessColor.accent)
            .labelsHidden()
    }
}

struct StillnessSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let label: (Option) -> String
    var compact: Bool = false
    var fillsWidth: Bool = false
    var isEnabled: Bool = true
    let onSelect: (Option) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var indicator

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    guard isEnabled else { return }
                    withAnimation(reduceMotion ? nil : StillnessMotion.easeOut(0.2)) {
                        onSelect(option)
                    }
                } label: {
                    Text(label(option))
                        .font(compact ? StillnessFont.captionMedium : StillnessFont.bodyMedium)
                        .foregroundStyle(isSelected ? StillnessColor.ink : StillnessColor.ink2)
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 9 : 12)
                        .frame(maxWidth: fillsWidth ? .infinity : nil)
                        .frame(height: compact ? 22 : 26)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(StillnessColor.segmentIndicator)
                                    .shadow(color: .black.opacity(0.12), radius: 1.5, y: 1)
                                    .matchedGeometryEffect(id: "indicator", in: indicator)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(StillnessColor.fill, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .fixedSize(horizontal: !fillsWidth, vertical: true)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.5)
    }
}

struct StillnessStepper: View {
    let valueText: String
    let canDecrease: Bool
    let canIncrease: Bool
    let decreaseLabel: String
    let increaseLabel: String
    let onDecrease: () -> Void
    let onIncrease: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            stepButton(symbol: "minus", label: decreaseLabel, isEnabled: canDecrease, action: onDecrease)
            Text(valueText)
                .font(StillnessFont.captionSemibold)
                .foregroundStyle(StillnessColor.ink)
                .lineLimit(1)
                .frame(minWidth: 38)
            stepButton(symbol: "plus", label: increaseLabel, isEnabled: canIncrease, action: onIncrease)
        }
        .padding(2)
        .background(StillnessColor.fill, in: RoundedRectangle(cornerRadius: StillnessRadius.control, style: .continuous))
    }

    private func stepButton(symbol: String, label: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(StillnessColor.ink2)
                .frame(width: 22, height: 22)
                .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(StillnessPressStyle(scale: 0.9))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}

// MARK: - Progress, Pills, Tiles

struct StillnessProgressBar: View {
    let progress: Double
    var fill: Color = StillnessColor.accent
    var height: CGFloat = 4

    var body: some View {
        let clamped = min(max(progress, 0), 1)
        Capsule()
            .fill(StillnessColor.fill)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(fill)
                        .frame(width: proxy.size.width * clamped)
                }
            }
            .clipShape(Capsule())
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

struct StillnessStatusPill: View {
    let text: String
    let isOn: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(isOn ? StillnessColor.accent : StillnessColor.ink3)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(text)
                .font(StillnessFont.microSemibold)
                .lineLimit(1)
        }
        .foregroundStyle(isOn ? StillnessColor.accent : StillnessColor.ink2)
        .padding(.horizontal, 8)
        .frame(height: 20)
        .background(isOn ? StillnessColor.accentSoft : StillnessColor.fill, in: Capsule())
        .fixedSize()
    }
}

/// A quiet first-letter tile; no guessed brand glyphs.
struct MonogramTile: View {
    let domain: String
    var isDimmed: Bool = false
    var size: CGFloat = 28

    private var letter: String {
        domain.first.map { String($0).uppercased() } ?? "•"
    }

    var body: some View {
        Text(letter)
            .font(.system(size: size * 0.43, weight: .semibold))
            .foregroundStyle(StillnessColor.ink2)
            .frame(width: size, height: size)
            .background(StillnessColor.fill, in: RoundedRectangle(cornerRadius: size * 0.25, style: .continuous))
            .opacity(isDimmed ? 0.45 : 1)
            .accessibilityHidden(true)
    }
}

struct StillnessBrandBadge: View {
    var size: CGFloat = 26

    var body: some View {
        BrandMarkImage(size: size)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

/// The last row of a site list: type a domain and add it in place.
struct StillnessAddSiteRow: View {
    @Binding var text: String
    let placeholder: String
    let canSubmit: Bool
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 11) {
            RoundedRectangle(cornerRadius: StillnessRadius.control, style: .continuous)
                .strokeBorder(StillnessColor.ink3, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2.5]))
                .frame(width: 28, height: 28)
                .overlay {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(StillnessColor.ink2)
                }
                .accessibilityHidden(true)

            TextField(placeholder, text: $text, prompt: Text(placeholder).foregroundStyle(StillnessColor.ink3))
                .font(StillnessFont.body)
                .foregroundStyle(StillnessColor.ink)
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit {
                    if canSubmit { onSubmit() }
                }

            StillnessButton(title: "Add", kind: .soft, size: .small, isEnabled: canSubmit) {
                if canSubmit { onSubmit() }
            }
            .accessibilityLabel("Add website")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
    }
}

// MARK: - Continuous Hold-to-Unlock State & Button

struct HoldProgressTracker: Equatable, Sendable {
    enum TickOutcome: Equatable, Sendable {
        case idle
        case holding(progress: Double, secondsLeft: Int)
        case completed
    }

    enum ReleaseOutcome: Equatable, Sendable {
        case ignored
        case aborted
    }

    let duration: TimeInterval
    private(set) var pressStart: Date?
    private(set) var hasCompleted = false

    init(duration: TimeInterval) {
        self.duration = max(0.1, duration)
    }

    var isHolding: Bool { pressStart != nil }

    var totalSeconds: Int { max(1, Int(duration.rounded())) }

    mutating func begin(at date: Date) {
        pressStart = date
        hasCompleted = false
    }

    mutating func tick(at date: Date) -> TickOutcome {
        guard let pressStart else { return .idle }
        let elapsed = max(0, date.timeIntervalSince(pressStart))
        if elapsed >= duration {
            self.pressStart = nil
            self.hasCompleted = true
            return .completed
        }
        let progress = min(max(elapsed / duration, 0), 1)
        let remaining = max(0, duration - elapsed)
        let secondsLeft = min(totalSeconds, max(1, Int(ceil(remaining))))
        return .holding(progress: progress, secondsLeft: secondsLeft)
    }

    mutating func release(at date: Date) -> ReleaseOutcome {
        guard let pressStart else { return .ignored }
        self.pressStart = nil
        if hasCompleted {
            return .ignored
        }
        let elapsed = max(0, date.timeIntervalSince(pressStart))
        if elapsed >= 0.5 && elapsed < duration {
            return .aborted
        }
        return .ignored
    }
}

/// Hold-to-confirm button with a locked width (no layout shift). The fill is drawn every frame from the
/// press time, so it moves at a constant rate; letting go drains it quickly instead of snapping to zero.
struct StillnessHoldButton: View {
    private static let releaseDuration: TimeInterval = 0.2

    let idleTitle: String
    let holdingTitle: (Int) -> String
    let duration: TimeInterval
    var compact: Bool = false
    var onAbort: (() -> Void)? = nil
    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tracker: HoldProgressTracker
    @State private var secondsLeft: Int
    @State private var holdTask: Task<Void, Never>?
    @State private var releaseFrom: Double = 0
    @State private var releaseStart: Date?

    init(
        idleTitle: String,
        holdingTitle: @escaping (Int) -> String,
        duration: TimeInterval,
        compact: Bool = false,
        onAbort: (() -> Void)? = nil,
        onComplete: @escaping () -> Void
    ) {
        self.idleTitle = idleTitle
        self.holdingTitle = holdingTitle
        self.duration = duration
        self.compact = compact
        self.onAbort = onAbort
        self.onComplete = onComplete
        let initialTracker = HoldProgressTracker(duration: duration)
        _tracker = State(initialValue: initialTracker)
        _secondsLeft = State(initialValue: initialTracker.totalSeconds)
    }

    private var height: CGFloat { compact ? 28 : 38 }
    private var horizontalPadding: CGFloat { compact ? 12 : 18 }
    private var radius: CGFloat { compact ? StillnessRadius.button : StillnessRadius.largeButton }
    private var labelFont: Font {
        Font.system(size: compact ? 12 : 14, weight: .semibold).monospacedDigit()
    }
    private var totalSeconds: Int { max(1, Int(duration.rounded())) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Hidden sizing envelope keeps the width fixed across idle, 2-digit, and 1-digit states.
        ZStack {
            Text(idleTitle).hidden()
            Text(holdingTitle(totalSeconds)).hidden()
            Text(idleTitle)
                .opacity(tracker.isHolding ? 0 : 1)
            Text(holdingTitle(secondsLeft))
                .opacity(tracker.isHolding ? 1 : 0)
        }
        .animation(.easeOut(duration: 0.12), value: tracker.isHolding)
        .font(labelFont)
        .lineLimit(1)
        .foregroundStyle(StillnessColor.red)
        .padding(.horizontal, horizontalPadding)
        .frame(height: height)
        .background {
            ZStack(alignment: .leading) {
                shape.fill(StillnessColor.redSoft)
                TimelineView(.animation(paused: !tracker.isHolding && releaseStart == nil)) { context in
                    Rectangle()
                        .fill(StillnessColor.redFill)
                        .scaleEffect(x: fillFraction(at: context.date), y: 1, anchor: .leading)
                }
            }
            .clipShape(shape)
        }
        .overlay {
            HoldMouseOverlay(
                isHolding: tracker.isHolding,
                onPressBegan: beginHold,
                onPressEnded: cancelHold
            )
        }
        .scaleEffect(tracker.isHolding ? 0.98 : 1)
        .animation(StillnessMotion.press, value: tracker.isHolding)
        .contentShape(shape)
        .onChange(of: duration) { _, newDuration in
            if !tracker.isHolding {
                tracker = HoldProgressTracker(duration: newDuration)
                secondsLeft = tracker.totalSeconds
            }
        }
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
            releaseStart = nil
            tracker = HoldProgressTracker(duration: duration)
            secondsLeft = tracker.totalSeconds
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(idleTitle)
        .accessibilityValue(tracker.isHolding ? "\(secondsLeft) seconds left" : "")
        .accessibilityHint(
            tracker.isHolding
                ? "Activate again to stop."
                : "Starts a \(totalSeconds)-second hold. Activate again to stop before it finishes."
        )
        .accessibilityAddTraits(.isButton)
        // VoiceOver can't press and hold, so activating starts the same timed hold and activating again stops it.
        // The full wait still applies; this is an alternative input, not a shortcut.
        .accessibilityAction {
            toggleAccessibilityHold()
        }
        .accessibilityAction(named: tracker.isHolding ? "Stop holding" : "Start holding") {
            toggleAccessibilityHold()
        }
    }

    private func toggleAccessibilityHold() {
        if tracker.isHolding {
            cancelHold()
        } else {
            beginHold()
        }
    }

    private func pressFraction(at date: Date) -> Double {
        guard let start = tracker.pressStart else { return 0 }
        return min(max(date.timeIntervalSince(start) / tracker.duration, 0), 1)
    }

    private func fillFraction(at date: Date) -> Double {
        if tracker.isHolding {
            return pressFraction(at: date)
        }
        guard let releaseStart else { return 0 }
        let t = min(max(date.timeIntervalSince(releaseStart) / Self.releaseDuration, 0), 1)
        return releaseFrom * pow(1 - t, 3)
    }

    private func beginHold() {
        holdTask?.cancel()
        releaseStart = nil
        var fresh = HoldProgressTracker(duration: duration)
        fresh.begin(at: Date())
        tracker = fresh
        secondsLeft = fresh.totalSeconds

        let verifyPhysicalLeftButton = (NSEvent.pressedMouseButtons & 1) != 0

        holdTask = Task { @MainActor in
            while !Task.isCancelled {
                // Verify the physical left mouse button is still down when reported at press start,
                // so a swallowed mouseUp can never complete hands-free.
                if verifyPhysicalLeftButton && (NSEvent.pressedMouseButtons & 1) == 0 {
                    cancelHold()
                    return
                }
                let outcome = tracker.tick(at: Date())
                switch outcome {
                case .idle:
                    return
                case .holding(_, let left):
                    secondsLeft = left
                case .completed:
                    secondsLeft = tracker.totalSeconds
                    holdTask = nil
                    NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
                    onComplete()
                    return
                }
                try? await Task.sleep(for: .milliseconds(33))
            }
        }
    }

    private func cancelHold() {
        holdTask?.cancel()
        holdTask = nil
        let now = Date()
        let drainFrom = pressFraction(at: now)
        let outcome = tracker.release(at: now)
        secondsLeft = tracker.totalSeconds
        if !reduceMotion && drainFrom > 0 {
            releaseFrom = drainFrom
            releaseStart = now
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Int(Self.releaseDuration * 1_000) + 40))
                if releaseStart == now {
                    releaseStart = nil
                }
            }
        }
        if outcome == .aborted {
            onAbort?()
        }
    }
}

/// Native AppKit press monitor that tracks left-mouse down/drag/up directly without SwiftUI gesture cancellation.
private struct HoldMouseOverlay: NSViewRepresentable {
    let isHolding: Bool
    let onPressBegan: () -> Void
    let onPressEnded: () -> Void

    func makeNSView(context: Context) -> HoldPressNSView {
        let view = HoldPressNSView()
        view.onPressBegan = onPressBegan
        view.onPressEnded = onPressEnded
        return view
    }

    func updateNSView(_ nsView: HoldPressNSView, context: Context) {
        nsView.onPressBegan = onPressBegan
        nsView.onPressEnded = onPressEnded
        nsView.syncHoldingState(isHolding)
    }
}

private final class HoldPressNSView: NSView {
    private static let dragTolerance: CGFloat = 56

    var onPressBegan: (() -> Void)?
    var onPressEnded: (() -> Void)?

    private var isTrackingPress = false

    func syncHoldingState(_ isHolding: Bool) {
        if !isHolding {
            isTrackingPress = false
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        NotificationCenter.default.removeObserver(self)
        if isTrackingPress {
            endTracking()
        }
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCancelNotification),
            name: NSWindow.didResignKeyNotification,
            object: window
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCancelNotification),
            name: NSWindow.willCloseNotification,
            object: window
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleCancelNotification),
            name: NSApplication.didResignActiveNotification,
            object: NSApp
        )
    }

    @objc private func handleCancelNotification(_ notification: Notification) {
        endTrackingIfNeeded()
    }

    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control) else { return }
        guard !isTrackingPress else { return }
        isTrackingPress = true
        onPressBegan?()
    }

    override func rightMouseDown(with event: NSEvent) {
        endTrackingIfNeeded()
    }

    override func otherMouseDown(with event: NSEvent) {
        endTrackingIfNeeded()
    }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingPress else { return }
        let point = convert(event.locationInWindow, from: nil)
        let allowedRect = bounds.insetBy(dx: -Self.dragTolerance, dy: -Self.dragTolerance)
        if !allowedRect.contains(point) {
            endTracking()
        }
    }

    override func mouseUp(with event: NSEvent) {
        endTrackingIfNeeded()
    }

    private func endTrackingIfNeeded() {
        guard isTrackingPress else { return }
        endTracking()
    }

    private func endTracking() {
        isTrackingPress = false
        onPressEnded?()
    }
}
