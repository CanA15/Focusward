import AppKit
import SwiftUI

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
            hasCompleted = true
            return .completed
        }
        let progress = min(max(elapsed / duration, 0), 1)
        let secondsLeft = min(totalSeconds, max(1, Int(ceil(max(0, duration - elapsed)))))
        return .holding(progress: progress, secondsLeft: secondsLeft)
    }

    mutating func release(at date: Date) -> ReleaseOutcome {
        guard let pressStart else { return .ignored }
        self.pressStart = nil
        if hasCompleted { return .ignored }
        let elapsed = max(0, date.timeIntervalSince(pressStart))
        let minimumAbortSeconds = max(1.5, duration * 0.15)
        return elapsed >= minimumAbortSeconds && elapsed < duration ? .aborted : .ignored
    }
}

/// Hold-to-confirm button with a locked width (no layout shift). The fill is drawn every frame from the
/// press time, so it moves at a constant rate; letting go drains it quickly instead of snapping to zero.
struct StillnessHoldButton: View {
    private static let releaseDuration: TimeInterval = 0.2

    let idleTitle: String
    var holdingTitle: (Int) -> String = { "Keep holding · \($0)s" }
    let duration: TimeInterval
    var compact: Bool = false
    var onAbort: (() -> Void)? = nil
    let onComplete: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var tracker: HoldProgressTracker?
    @State private var secondsLeft: Int?
    @State private var holdTask: Task<Void, Never>?
    @State private var releaseFrom: Double = 0
    @State private var releaseStart: Date?

    private var isHolding: Bool { tracker?.isHolding ?? false }
    private var totalSeconds: Int { max(1, Int(duration.rounded())) }
    private var displayedSecondsLeft: Int { secondsLeft ?? totalSeconds }

    var body: some View {
        let radius = compact ? StillnessRadius.button : StillnessRadius.largeButton
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let pressAnimation = reduceMotion ? StillnessMotion.fade : StillnessMotion.press
        // Hidden sizing envelope keeps the width fixed across idle, 2-digit, and 1-digit states.
        ZStack {
            Text(idleTitle).hidden()
            Text(holdingTitle(totalSeconds)).hidden()
            Text(idleTitle).opacity(isHolding ? 0 : 1)
            Text(holdingTitle(displayedSecondsLeft)).opacity(isHolding ? 1 : 0)
        }
        .animation(pressAnimation, value: isHolding)
        .font(compact ? StillnessFont.captionSemibold : StillnessFont.largeButton)
        .lineLimit(1)
        .foregroundStyle(StillnessColor.red)
        .padding(.horizontal, compact ? 12 : 18)
        .frame(height: compact ? 28 : 38)
        .background {
            ZStack(alignment: .leading) {
                shape.fill(StillnessColor.redSoft)
                TimelineView(.animation(paused: !isHolding && releaseStart == nil)) { context in
                    Rectangle()
                        .fill(StillnessColor.redFill)
                        .scaleEffect(x: fillFraction(at: context.date), y: 1, anchor: .leading)
                }
            }
            .clipShape(shape)
        }
        .overlay {
            HoldMouseOverlay(isHolding: isHolding, onPressBegan: beginHold, onPressEnded: cancelHold)
        }
        .scaleEffect(isHolding && !reduceMotion ? 0.98 : 1)
        .animation(pressAnimation, value: isHolding)
        .contentShape(shape)
        .onDisappear {
            holdTask?.cancel()
            holdTask = nil
            releaseStart = nil
            tracker = nil
            secondsLeft = nil
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(idleTitle)
        .accessibilityValue(isHolding ? "\(countText(displayedSecondsLeft, singular: "second")) left" : "")
        .accessibilityHint(
            isHolding
                ? "Activate again to cancel."
                : "Starts a \(totalSeconds)-second hold. Activate again to cancel."
        )
        .accessibilityAddTraits(.isButton)
        // VoiceOver can't press and hold, so activating starts the same timed hold and activating again stops it.
        // The full wait still applies; this is an alternative input, not a shortcut.
        .accessibilityAction { toggleAccessibilityHold() }
        .accessibilityAction(named: isHolding ? "Cancel hold" : "Start hold") { toggleAccessibilityHold() }
    }

    private func toggleAccessibilityHold() {
        isHolding ? cancelHold() : beginHold()
    }

    private func pressFraction(at date: Date) -> Double {
        guard let tracker, let start = tracker.pressStart else { return 0 }
        return min(max(date.timeIntervalSince(start) / tracker.duration, 0), 1)
    }

    private func fillFraction(at date: Date) -> Double {
        if isHolding { return pressFraction(at: date) }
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
                guard var current = tracker else { return }
                let outcome = current.tick(at: Date())
                tracker = current
                switch outcome {
                case .idle:
                    return
                case .holding(_, let left):
                    secondsLeft = left
                case .completed:
                    secondsLeft = nil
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
        var outcome: HoldProgressTracker.ReleaseOutcome = .ignored
        if var current = tracker {
            outcome = current.release(at: now)
            tracker = current
        }
        secondsLeft = nil
        if !reduceMotion && drainFrom > 0 {
            releaseFrom = drainFrom
            releaseStart = now
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(Int(Self.releaseDuration * 1_000) + 40))
                if releaseStart == now { releaseStart = nil }
            }
        }
        if outcome == .aborted { onAbort?() }
    }
}

/// Native AppKit press monitor that tracks left-mouse down/drag/up directly without SwiftUI gesture cancellation.
private struct HoldMouseOverlay: NSViewRepresentable {
    let isHolding: Bool
    let onPressBegan: () -> Void
    let onPressEnded: () -> Void

    func makeNSView(context: Context) -> HoldPressNSView {
        let view = HoldPressNSView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: HoldPressNSView, context: Context) {
        nsView.onPressBegan = onPressBegan
        nsView.onPressEnded = onPressEnded
        if !isHolding { nsView.isTrackingPress = false }
    }
}

private final class HoldPressNSView: NSView {
    private static let dragTolerance: CGFloat = 56

    var onPressBegan: (() -> Void)?
    var onPressEnded: (() -> Void)?
    var isTrackingPress = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        NotificationCenter.default.removeObserver(self)
        endTrackingIfNeeded()
        super.viewWillMove(toWindow: newWindow)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard let window else { return }
        let cancelNotifications: [(Notification.Name, AnyObject)] = [
            (NSWindow.didResignKeyNotification, window),
            (NSWindow.willCloseNotification, window),
            (NSApplication.didResignActiveNotification, NSApp),
        ]
        for (name, object) in cancelNotifications {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleCancelNotification),
                name: name,
                object: object
            )
        }
    }

    @objc private func handleCancelNotification(_ notification: Notification) {
        endTrackingIfNeeded()
    }

    override func mouseDown(with event: NSEvent) {
        guard !event.modifierFlags.contains(.control), !isTrackingPress else { return }
        isTrackingPress = true
        onPressBegan?()
    }

    override func rightMouseDown(with event: NSEvent) { endTrackingIfNeeded() }
    override func otherMouseDown(with event: NSEvent) { endTrackingIfNeeded() }
    override func mouseUp(with event: NSEvent) { endTrackingIfNeeded() }

    override func mouseDragged(with event: NSEvent) {
        guard isTrackingPress else { return }
        let point = convert(event.locationInWindow, from: nil)
        if !bounds.insetBy(dx: -Self.dragTolerance, dy: -Self.dragTolerance).contains(point) {
            endTrackingIfNeeded()
        }
    }

    private func endTrackingIfNeeded() {
        guard isTrackingPress else { return }
        isTrackingPress = false
        onPressEnded?()
    }
}
