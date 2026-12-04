import AppKit
import SwiftUI

// MARK: - Color Tokens

enum StillnessColor {
    // Primary cool graphite-slate (light) / cool-slate (dark)
    static let primary = adaptive(light: 0x3A485B, dark: 0xB9C7DF)
    static let onPrimary = adaptive(light: 0xFFFFFF, dark: 0x233144)
    static let primaryContainer = adaptive(light: 0x475569, dark: 0x475569)
    static let onPrimaryContainer = adaptive(light: 0xFFFFFF, dark: 0xFFFFFF)

    // Secondary sage-teal (live protection, timed-friction safeguards, peak highlights)
    static let secondary = adaptive(light: 0x006A63, dark: 0x80D5CB)
    static let onSecondary = adaptive(light: 0xFFFFFF, dark: 0x003733)
    static let secondaryContainer = adaptive(light: 0xD2F2EE, dark: 0x007068)
    static let onSecondaryContainer = adaptive(light: 0x004D47, dark: 0x9AF0E5)
    static let accent = adaptive(light: 0x006A63, dark: 0x007068)
    static let liveDot = adaptive(light: 0x006A63, dark: 0x80D5CB)

    // Crimson reserved strictly for timed-friction unlock warnings and limit-reached states
    static let error = adaptive(light: 0xBA1A1A, dark: 0xFFB4AB)
    static let onError = adaptive(light: 0xFFFFFF, dark: 0x690005)
    static let errorContainer = adaptive(light: 0xFFDAD6, dark: 0x93000A)
    static let onErrorContainer = adaptive(light: 0x93000A, dark: 0xFFDAD6)

    // Surfaces (frosted alabaster in light; strictly neutral obsidian-slate in dark, no green tint)
    static let surface = adaptive(light: 0xF4F6F9, dark: 0x101416)
    static let surfaceBright = adaptive(light: 0xFFFFFF, dark: 0x363A3C)
    static let surfaceContainerLowest = adaptive(light: 0xFFFFFF, dark: 0x0B0F11)
    static let surfaceContainerLow = adaptive(light: 0xECEFF4, dark: 0x191C1E)
    static let surfaceContainer = adaptive(light: 0xE5E8EE, dark: 0x1D2022)
    static let surfaceContainerHigh = adaptive(light: 0xDFE3E9, dark: 0x272A2D)
    static let surfaceContainerHighest = adaptive(light: 0xD8DCE3, dark: 0x323538)

    static let onSurface = adaptive(light: 0x191C1E, dark: 0xE0E3E6)
    static let onSurfaceVariant = adaptive(light: 0x44474C, dark: 0xC4C6CD)
    static let outline = adaptive(light: 0x75777D, dark: 0x8E9197)
    static let outlineVariant = adaptive(light: 0xCFD4DC, dark: 0x44474C)

    // Vibrancy-aware translucent material overlays (real desktop vibrancy shows through)
    static let windowBackdropTint = adaptive(
        light: 0xF4F6F9, lightAlpha: 0.46,
        dark: 0x101416, darkAlpha: 0.56
    )
    static let sidebarTint = adaptive(
        light: 0xECEFF4, lightAlpha: 0.50,
        dark: 0x191C1E, darkAlpha: 0.54
    )
    static let cardFill = adaptive(
        light: 0xFFFFFF, lightAlpha: 0.66,
        dark: 0x1D2022, darkAlpha: 0.68
    )
    static let popoverFill = adaptive(
        light: 0xFFFFFF, lightAlpha: 0.54,
        dark: 0x1D2022, darkAlpha: 0.66
    )
    static let popoverHeaderFill = adaptive(
        light: 0xECEFF4, lightAlpha: 0.55,
        dark: 0x191C1E, darkAlpha: 0.55
    )
    static let cardSpecularBorder = adaptive(
        light: 0xFFFFFF, lightAlpha: 0.85,
        dark: 0x363A3C, darkAlpha: 0.85
    )
    static let cardOutlineRing = adaptive(
        light: 0xCFD4DC, lightAlpha: 0.55,
        dark: 0x44474C, darkAlpha: 0.45
    )
    static let cardShadow = adaptive(
        light: 0x191C1E, lightAlpha: 0.06,
        dark: 0x000000, darkAlpha: 0.32
    )
    static let navSelectedFill = adaptive(
        light: 0xFFFFFF, lightAlpha: 0.86,
        dark: 0x0B0F11, darkAlpha: 0.86
    )
    static let navHoverFill = adaptive(
        light: 0xFFFFFF, lightAlpha: 0.55,
        dark: 0x1D2022, darkAlpha: 0.65
    )
    static let segmentedTrack = adaptive(
        light: 0xFFFFFF, lightAlpha: 0.65,
        dark: 0x1D2022, darkAlpha: 0.78
    )
    static let segmentedSelected = adaptive(
        light: 0xFFFFFF, lightAlpha: 0.96,
        dark: 0x0B0F11, darkAlpha: 0.94
    )
    static let rowHover = adaptive(
        light: 0xE5E8EE, lightAlpha: 0.45,
        dark: 0x272A2D, darkAlpha: 0.48
    )

    // Toggle thumb stays light gray (#C4C6CD) when turned off in dark mode for clear contrast
    static let toggleOffThumb = adaptive(light: 0xFFFFFF, dark: 0xC4C6CD)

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
    static let sm: CGFloat = 8
    static let standard: CGFloat = 10
    static let md: CGFloat = 14
    static let lg: CGFloat = 16
}

// MARK: - Typography (Native macOS SF Pro & SF Mono with Tabular Numerals)

enum StillnessFont {
    static let headlineLg = Font.system(size: 28, weight: .semibold)
    static let headlineMd = Font.system(size: 20, weight: .semibold)
    static let titleMd = Font.system(size: 16, weight: .semibold)
    static let titleSm = Font.system(size: 14, weight: .semibold)
    static let bodyLg = Font.system(size: 15, weight: .regular)
    static let bodyMd = Font.system(size: 14, weight: .regular)
    static let bodySm = Font.system(size: 12, weight: .regular)
    static let labelLg = Font.system(size: 14, weight: .semibold)
    static let labelMd = Font.system(size: 13, weight: .medium)
    static let labelSm = Font.system(size: 12, weight: .semibold)

    static let monoLg = Font.system(size: 36, weight: .medium, design: .monospaced).monospacedDigit()
    static let monoHeadline = Font.system(size: 20, weight: .semibold, design: .monospaced).monospacedDigit()
    static let monoMd = Font.system(size: 13, weight: .regular, design: .monospaced).monospacedDigit()
    static let monoSm = Font.system(size: 12, weight: .regular, design: .monospaced).monospacedDigit()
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

struct StillnessWindowBackdrop: View {
    var body: some View {
        ZStack {
            VibrancyView(material: .underWindowBackground, blendingMode: .behindWindow)
            StillnessColor.windowBackdropTint
        }
        .ignoresSafeArea()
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
            StillnessColor.popoverFill
        }
        .ignoresSafeArea()
    }
}

// MARK: - Reusable Stillness Components

struct StillnessCard<Content: View>: View {
    var cornerRadius: CGFloat = StillnessRadius.md
    var padding: CGFloat = 20
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background {
                let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                ZStack {
                    shape.fill(.ultraThinMaterial)
                    shape.fill(StillnessColor.cardFill)
                }
                .overlay {
                    shape.strokeBorder(StillnessColor.cardSpecularBorder, lineWidth: 1)
                }
                .overlay {
                    shape.strokeBorder(StillnessColor.cardOutlineRing, lineWidth: 0.75)
                }
                .shadow(color: StillnessColor.cardShadow, radius: 10, y: 4)
            }
    }
}

struct StillnessDivider: View {
    var body: some View {
        Rectangle()
            .fill(StillnessColor.outlineVariant.opacity(0.6))
            .frame(height: 1)
    }
}

struct StillnessToggleStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            Capsule()
                .fill(configuration.isOn ? StillnessColor.primary : StillnessColor.surfaceContainerHighest)
                .frame(width: 40, height: 24)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(configuration.isOn ? StillnessColor.onPrimary : StillnessColor.toggleOffThumb)
                        .frame(width: 20, height: 20)
                        .padding(2)
                }
                .animation(.easeOut(duration: 0.1), value: configuration.isOn)
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

struct StillnessSegmentedControl<Option: Hashable>: View {
    let options: [Option]
    let selection: Option
    let label: (Option) -> String
    var isMonospaced: Bool = false
    var compact: Bool = false
    var isEnabled: Bool = true
    let onSelect: (Option) -> Void

    var body: some View {
        HStack(spacing: compact ? 2 : 4) {
            ForEach(options, id: \.self) { option in
                let isSelected = option == selection
                Button {
                    guard isEnabled else { return }
                    withAnimation(.easeOut(duration: 0.1)) {
                        onSelect(option)
                    }
                } label: {
                    Text(label(option))
                        .font(
                            compact
                                ? (isMonospaced ? StillnessFont.monoSm : StillnessFont.labelSm)
                                : (isMonospaced ? StillnessFont.monoMd : StillnessFont.labelMd)
                        )
                        .foregroundStyle(isSelected ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                        .padding(.horizontal, compact ? 8 : 12)
                        .padding(.vertical, compact ? 3 : 5)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous)
                                    .fill(StillnessColor.segmentedSelected)
                                    .shadow(color: StillnessColor.cardShadow, radius: 2, y: 1)
                            }
                        }
                        .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(!isEnabled)
            }
        }
        .padding(compact ? 3 : 4)
        .background {
            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                .fill(StillnessColor.segmentedTrack)
                .overlay {
                    RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                        .strokeBorder(StillnessColor.outlineVariant.opacity(0.55), lineWidth: 1)
                }
        }
        .opacity(isEnabled ? 1 : 0.55)
    }
}

struct StillnessSearchAddBar: View {
    @Binding var text: String
    let placeholder: String
    let accessibilityLabel: String
    var canSubmit: Bool = true
    let onSubmit: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(StillnessColor.outline)
                .accessibilityHidden(true)

            TextField(accessibilityLabel, text: $text, prompt: Text(placeholder).foregroundStyle(StillnessColor.outline))
                .font(StillnessFont.bodyMd)
                .foregroundStyle(StillnessColor.onSurface)
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit {
                    if canSubmit { onSubmit() }
                }

            Button {
                if canSubmit { onSubmit() }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(canSubmit ? StillnessColor.primary : StillnessColor.onSurfaceVariant.opacity(0.5))
                    .frame(width: 28, height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous)
                            .fill(canSubmit ? StillnessColor.surfaceContainerLow : .clear)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .accessibilityLabel("Add website")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background {
            let shape = RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
            ZStack {
                shape.fill(.ultraThinMaterial)
                shape.fill(StillnessColor.cardFill)
            }
            .overlay {
                shape.strokeBorder(StillnessColor.cardSpecularBorder, lineWidth: 1)
            }
            .overlay {
                shape.strokeBorder(StillnessColor.cardOutlineRing, lineWidth: 0.75)
            }
            .shadow(color: StillnessColor.cardShadow, radius: 6, y: 2)
        }
    }
}

struct StillnessProgressBar: View {
    let progress: Double
    var fill: Color = StillnessColor.accent
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { proxy in
            let clamped = min(max(progress, 0), 1)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(StillnessColor.surfaceContainer)
                Capsule()
                    .fill(fill)
                    .frame(width: proxy.size.width * clamped)
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct StillnessStatusPill: View {
    let text: String
    var icon: String? = nil
    var showDot: Bool = false
    var style: PillStyle = .secondary

    enum PillStyle {
        case secondary
        case error
        case neutral
    }

    private var background: Color {
        switch style {
        case .secondary: StillnessColor.secondaryContainer
        case .error: StillnessColor.errorContainer
        case .neutral: StillnessColor.surfaceContainer
        }
    }

    private var foreground: Color {
        switch style {
        case .secondary: StillnessColor.onSecondaryContainer
        case .error: StillnessColor.onErrorContainer
        case .neutral: StillnessColor.onSurfaceVariant
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            if showDot {
                Circle()
                    .fill(style == .secondary ? StillnessColor.liveDot : StillnessColor.outline)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
            }
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(StillnessFont.labelMd.monospacedDigit())
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(background, in: Capsule())
        .fixedSize(horizontal: true, vertical: false)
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

/// Timed-friction hold button with locked width (zero layout shift), continuous linear progress fill,
/// and deterministic AppKit mouse-press tracking so holds always finish reliably.
struct StillnessHoldButton: View {
    let idleTitle: String
    let holdingTitle: (Int) -> String
    let duration: TimeInterval
    var compact: Bool = false
    var onAbort: (() -> Void)? = nil
    let onComplete: () -> Void

    @State private var tracker: HoldProgressTracker
    @State private var progress: Double = 0
    @State private var secondsLeft: Int
    @State private var holdTask: Task<Void, Never>?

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

    private var horizontalPadding: CGFloat { compact ? 12 : 20 }
    private var verticalPadding: CGFloat { compact ? 7 : 11 }
    private var labelFont: Font { compact ? StillnessFont.labelMd : StillnessFont.labelLg }
    private var totalSeconds: Int { max(1, Int(duration.rounded())) }

    private var displayTitle: String {
        tracker.isHolding ? holdingTitle(secondsLeft) : idleTitle
    }

    var body: some View {
        HStack(spacing: compact ? 6 : 8) {
            Image(systemName: "hand.tap")
                .font(.system(size: compact ? 12 : 14, weight: .semibold))
                .accessibilityHidden(true)

            // Hidden sizing envelope keeps button width fixed across idle, 2-digit, and 1-digit states.
            ZStack {
                Text(idleTitle)
                    .hidden()
                    .accessibilityHidden(true)
                Text(holdingTitle(totalSeconds))
                    .hidden()
                    .accessibilityHidden(true)
                Text(displayTitle)
            }
            .font(labelFont.monospacedDigit())
            .lineLimit(1)
        }
        .foregroundStyle(StillnessColor.onErrorContainer)
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .background {
            let shape = RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
            ZStack(alignment: .leading) {
                shape.fill(StillnessColor.errorContainer)
                GeometryReader { proxy in
                    Rectangle()
                        .fill(StillnessColor.error.opacity(0.28))
                        .frame(width: proxy.size.width * progress)
                }
            }
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(StillnessColor.error.opacity(0.35), lineWidth: 1)
            }
        }
        .overlay {
            HoldMouseOverlay(
                isHolding: tracker.isHolding,
                onPressBegan: beginHold,
                onPressEnded: cancelHold
            )
        }
        .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous))
        .onChange(of: duration) { _, newDuration in
            if !tracker.isHolding {
                tracker = HoldProgressTracker(duration: newDuration)
                secondsLeft = tracker.totalSeconds
            }
        }
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
            progress = 0
            tracker = HoldProgressTracker(duration: duration)
            secondsLeft = tracker.totalSeconds
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(idleTitle)
        .accessibilityHint("Press and hold continuously for \(totalSeconds) seconds to unlock.")
        .accessibilityAddTraits(.isButton)
    }

    private func beginHold() {
        holdTask?.cancel()
        var fresh = HoldProgressTracker(duration: duration)
        fresh.begin(at: Date())
        tracker = fresh
        progress = 0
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
                case .holding(let currentProgress, let left):
                    progress = currentProgress
                    secondsLeft = left
                case .completed:
                    progress = 0
                    secondsLeft = tracker.totalSeconds
                    holdTask = nil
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
        let outcome = tracker.release(at: Date())
        progress = 0
        secondsLeft = tracker.totalSeconds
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

// MARK: - Domain Icon Badge

struct DomainIconBadge: View {
    let domain: String
    var isDimmed: Bool = false
    var size: CGFloat = 36

    var body: some View {
        RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
            .fill(StillnessColor.surfaceContainerLow)
            .overlay {
                RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                    .strokeBorder(StillnessColor.outlineVariant.opacity(0.6), lineWidth: 1)
            }
            .overlay {
                Image(systemName: Self.symbolName(for: domain))
                    .font(.system(size: size * 0.44, weight: .medium))
                    .foregroundStyle(isDimmed ? StillnessColor.onSurfaceVariant : StillnessColor.onSurface)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    static func symbolName(for domain: String) -> String {
        let lower = domain.lowercased()
        if lower.contains("youtube") || lower.contains("vimeo") || lower.contains("netflix") {
            return "play.rectangle"
        }
        if lower.contains("reddit") || lower.contains("discord") || lower.contains("slack") {
            return "bubble.left.and.bubble.right"
        }
        if lower.contains("news") || lower.contains("ycombinator") || lower.contains("nytimes") || lower.contains("bbc") {
            return "newspaper"
        }
        if lower.contains("instagram") || lower.contains("tiktok") || lower.contains("pinterest") {
            return "film"
        }
        if lower.contains("twitch") {
            return "tv"
        }
        if lower.contains("figma") || lower.contains("dribbble") || lower.contains("behance") {
            return "paintbrush"
        }
        return "globe"
    }
}

// MARK: - Brand Badge

struct StillnessBrandBadge: View {
    var size: CGFloat = 32

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(StillnessColor.primary)
                .shadow(color: StillnessColor.cardShadow, radius: 3, y: 1)
            BrandMarkImage(size: size * 0.72)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Primary Action Button & Wrapping Flow Layout

struct StillnessPrimaryButton: View {
    let title: String
    var icon: String? = nil
    var compact: Bool = false
    var isEnabled: Bool = true
    let action: () -> Void

    @State private var isHovered = false

    private var fillColor: Color {
        isHovered && isEnabled ? StillnessColor.primaryContainer : StillnessColor.primary
    }

    private var labelColor: Color {
        isHovered && isEnabled ? StillnessColor.onPrimaryContainer : StillnessColor.onPrimary
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: compact ? 5 : 8) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: compact ? 11 : 13, weight: .semibold))
                }
                Text(title)
                    .font(compact ? StillnessFont.labelMd.monospacedDigit() : StillnessFont.labelLg)
                    .lineLimit(1)
            }
            .foregroundStyle(labelColor)
            .padding(.horizontal, compact ? 12 : 20)
            .padding(.vertical, compact ? 7 : 12)
            .background(
                RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                    .fill(fillColor)
            )
            .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous))
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
        .onHover { isHovered = $0 }
    }
}

struct StillnessFlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > maxWidth {
                currentX = 0
                currentY += rowHeight + lineSpacing
                rowHeight = 0
            }
            usedWidth = max(usedWidth, currentX + size.width)
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + spacing
        }

        return CGSize(width: usedWidth, height: currentY + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var currentX: CGFloat = 0
        var currentY: CGFloat = 0
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if currentX > 0 && currentX + size.width > bounds.width + 0.5 {
                currentX = 0
                currentY += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(
                at: CGPoint(x: bounds.minX + currentX, y: bounds.minY + currentY),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: size.width, height: size.height)
            )
            rowHeight = max(rowHeight, size.height)
            currentX += size.width + spacing
        }
    }
}
