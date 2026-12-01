import AppKit
import SwiftUI

// The layout follows a macOS alert: the app icon, a title, a message, and full-width buttons.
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
        VStack(spacing: 0) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 64, height: 64)
                .accessibilityHidden(true)
            Text(step == .confirm ? confirmTitle : holdTitle)
                .font(.headline)
                .padding(.top, 12)
            message()
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            actions
                .padding(.top, 18)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 20)
        .padding(.top, 24)
        .padding(.bottom, 18)
        .frame(width: 320)
    }

    @ViewBuilder
    private var actions: some View {
        switch step {
        case .confirm:
            HStack(spacing: 8) {
                Button(role: .cancel) { dismiss() } label: {
                    Text(cancelTitle)
                        .frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.cancelAction)
                Button {
                    step = .hold
                } label: {
                    Text("Continue")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        case .hold:
            VStack(spacing: 0) {
                HoldToConfirmButton(title: holdButtonTitle, tint: .red) {
                    onConfirm()
                    dismiss()
                }
                Text(HoldToConfirmButton.instruction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                Button(role: .cancel) { dismiss() } label: {
                    Text(cancelTitle)
                        .frame(maxWidth: .infinity)
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
                .padding(.top, 14)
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
    let action: () -> Void
    @State private var pressStart: Date?

    init(title: String, tint: Color, action: @escaping () -> Void) {
        self.title = title
        self.tint = tint
        self.action = action
    }

    var body: some View {
        Text(title)
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .overlay(alignment: .trailing) {
                if let pressStart {
                    TimelineView(.periodic(from: pressStart, by: 0.1)) { context in
                        Text("\(secondsLeft(since: pressStart, at: context.date)) s")
                            .font(.body.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .padding(.trailing, 14)
                }
            }
            .background {
                Capsule()
                    .fill(tint)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(.black.opacity(0.3))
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
    @State private var isHovered = false

    init(domain: String, isLocked: Bool, onRemove: @escaping () -> Void) {
        self.domain = domain
        self.isLocked = isLocked
        self.onRemove = onRemove
    }

    var body: some View {
        HStack(spacing: 10) {
            WebsiteTileView(domain: domain)
            Text(domain)
                .textSelection(.enabled)
            Spacer()
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityLabel("Locked")
            } else {
                // The button stays in the layout and in the accessibility tree when it is hidden.
                RemoveButton(domain: domain, action: onRemove)
                    .opacity(isHovered ? 1 : 0)
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if !isLocked {
                Button("Remove \(domain)", role: .destructive, action: onRemove)
            }
        }
    }
}

struct WebsiteTileView: View {
    private static let colors: [Color] = [.pink, .orange, .gray, .red, .cyan, .indigo, .green, .purple]

    let domain: String
    var size: CGFloat = 24

    var body: some View {
        Text(WebsiteTile.letter(for: domain))
            .font(.system(size: size / 2, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                Self.colors[WebsiteTile.colorIndex(for: domain) % Self.colors.count].gradient,
                in: RoundedRectangle(cornerRadius: size / 4, style: .continuous)
            )
            .accessibilityHidden(true)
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
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.tint)
                .frame(width: 24, height: 24)
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(.tertiary, style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                }
                .accessibilityHidden(true)
            TextField(accessibilityLabel, text: $text, prompt: Text("Add a website, such as youtube.com"))
                .textFieldStyle(.plain)
                .labelsHidden()
                .onSubmit {
                    if canAdd { onAdd() }
                }
            accessory
            Button("Add", action: onAdd)
                .buttonBorderShape(.capsule)
                .disabled(!canAdd)
        }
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
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(isHovered ? Color.secondary : Color.secondary.opacity(0.5))
        }
        .buttonStyle(.borderless)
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
        HStack(spacing: 6) {
            TextField(title, value: valueBinding, format: .number)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 52)
            Text(unit)
                .foregroundStyle(.secondary)
            Stepper(title, value: valueBinding, in: range, step: step)
                .labelsHidden()
        }
        .disabled(!isEnabled)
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

func countText(_ count: Int, singular: String) -> String {
    "\(count) \(singular)\(count == 1 ? "" : "s")"
}
