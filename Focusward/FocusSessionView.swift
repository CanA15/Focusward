import SwiftUI

struct FocusSessionView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var isConfirmingEarlyEnd = false

    init() {}

    var body: some View {
        @Bindable var bindableModel = model

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                FocusHero()

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Blocked Websites")
                        Spacer()
                        Text("\(model.domains.count)")
                            .monospacedDigit()
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.muted)
                    .padding(.bottom, 8)

                    HairlineRule()

                    if model.domains.isEmpty {
                        Text("No blocked websites. Add a website to start a session.")
                            .font(.system(size: 13))
                            .foregroundStyle(FocuswardPalette.muted)
                            .padding(.vertical, 14)
                        HairlineRule()
                    } else {
                        ForEach(model.domains, id: \.self) { domain in
                            WebsiteRow(domain: domain, isLocked: model.isSessionActive) {
                                withAnimation(.snappy) { model.removeDomain(domain) }
                            }
                            HairlineRule()
                        }
                    }

                    AddWebsiteRow(
                        text: $bindableModel.draftDomain,
                        accessibilityLabel: "Website to block"
                    ) {
                        withAnimation(.snappy) { model.addDraftDomain() }
                    }

                    HairlineRule()
                }
                .padding(.top, 28)

                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(
                        model.isSessionActive
                            ? "You can remove websites after the session ends."
                            : "Subdomains are blocked too. Everything stays on this Mac."
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.muted)

                    Spacer(minLength: 12)

                    if model.isSessionActive {
                        Button("End session early →") {
                            isConfirmingEarlyEnd = true
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(FocuswardPalette.ink)
                    }
                }
                .padding(.top, 16)
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("")
        .sheet(isPresented: $isConfirmingEarlyEnd) {
            ConfirmHoldAlertSheet(
                confirmTitle: "End the Session Early?",
                holdTitle: "Hold to End the Session",
                holdButtonTitle: "Hold to End Session",
                cancelTitle: "Keep Session"
            ) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let minutesLeft = (model.sessionSecondsLeft(at: context.date) + 59) / 60
                    Text("The session has \(FocusDuration.label(totalMinutes: minutesLeft)) left. All blocked websites open again.")
                }
            } onConfirm: {
                withAnimation(.smooth(duration: 0.35)) { model.endSessionEarly() }
            }
        }
    }
}

private struct FocusHero: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if model.isSessionActive {
                activeContent
            } else {
                setupContent
            }
        }
        .animation(.smooth(duration: 0.3), value: model.isSessionActive)
        .animation(.smooth(duration: 0.25), value: model.usesCustomDuration)
    }

    private var setupContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Focus Session")
                Spacer()
                TimelineView(.everyMinute) { context in
                    Text(endText(for: context.date.addingTimeInterval(TimeInterval(model.selectedDurationMinutes * 60))))
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(FocuswardPalette.muted)

            HStack(alignment: .bottom, spacing: 16) {
                LargeTimeText(seconds: model.selectedDurationMinutes * 60, countsDown: false)
                Spacer(minLength: 12)
                Button {
                    withAnimation(.smooth(duration: 0.35)) { model.startSession() }
                } label: {
                    Text("Start Session")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(FocuswardPalette.buttonForeground)
                        .padding(.horizontal, 22)
                        .padding(.vertical, 9)
                        .background(FocuswardPalette.buttonBackground, in: Capsule())
                }
                .buttonStyle(.plain)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Start Session (⌘Return)")
                .disabled(!model.canStartSession)
                .opacity(model.canStartSession ? 1 : 0.32)
                .padding(.bottom, 6)
            }
            .padding(.top, 14)
            .padding(.bottom, 22)

            DurationPicker()

            if model.usesCustomDuration {
                HStack(spacing: 24) {
                    NumberStepper(
                        title: "Hours",
                        unit: "hr",
                        value: model.customHours,
                        range: 0 ... FocusDuration.maximumHours,
                        step: 1,
                        onChange: model.setCustomHours
                    )
                    NumberStepper(
                        title: "Minutes",
                        unit: "min",
                        value: model.customMinutes,
                        range: 0 ... 59,
                        step: 5,
                        isEnabled: model.customHours < FocusDuration.maximumHours,
                        onChange: model.setCustomMinutes
                    )
                    Spacer()
                }
                .padding(.top, 14)
                .padding(.bottom, 14)
                .transition(.opacity.combined(with: .move(edge: .top)))
                HairlineRule()
            }
        }
    }

    private var activeContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(FocuswardPalette.activeDot)
                        .frame(width: 6, height: 6)
                        .accessibilityHidden(true)
                    Text("Blocking \(countText(model.domains.count, singular: "website"))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(FocuswardPalette.ink)
                }
                Spacer()
                if let end = model.sessionEnd {
                    Text(endText(for: end))
                        .font(.system(size: 12))
                        .foregroundStyle(FocuswardPalette.muted)
                }
            }

            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 0) {
                    LargeTimeText(seconds: model.sessionSecondsLeft(at: context.date), countsDown: true)
                        .padding(.top, 14)
                        .padding(.bottom, 16)

                    HairlineProgressBar(progress: model.sessionProgress(at: context.date) ?? 0)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                if let start = model.sessionStart {
                    Text(shortTimeText(for: start))
                        .monospacedDigit()
                }
                Spacer()
                Text("\(countText(model.redirectedTabCount, singular: "tab")) redirected")
                Spacer()
                if let end = model.sessionEnd {
                    Text(shortTimeText(for: end))
                        .monospacedDigit()
                }
            }
            .font(.system(size: 12))
            .foregroundStyle(FocuswardPalette.muted)
            .padding(.top, 8)
        }
    }
}

private struct LargeTimeText: View {
    let seconds: Int
    let countsDown: Bool

    var body: some View {
        Text(countdownText(seconds: seconds))
            .font(.system(size: 62, weight: .light).monospacedDigit())
            .tracking(-2.0)
            .foregroundStyle(FocuswardPalette.ink)
            .contentTransition(.numericText(countsDown: countsDown))
            .animation(.snappy, value: seconds)
    }
}

private struct DurationPicker: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 22) {
                ForEach(FocusDuration.presets, id: \.self) { minutes in
                    optionButton(
                        title: FocusDuration.compactLabel(totalMinutes: minutes),
                        option: .preset(minutes)
                    )
                }
                optionButton(title: "Custom", option: .custom)
                Spacer()
            }
            HairlineRule()
        }
    }

    private func optionButton(title: String, option: DurationOption) -> some View {
        let isSelected = model.durationOption == option
        return Button {
            withAnimation(.snappy(duration: 0.25)) {
                model.selectDuration(option)
            }
        } label: {
            Text(title)
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .tracking(-0.2)
                .foregroundStyle(isSelected ? FocuswardPalette.ink : FocuswardPalette.muted)
                .padding(.bottom, 10)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(isSelected ? FocuswardPalette.ink : .clear)
                        .frame(height: 1.5)
                }
        }
        .buttonStyle(.plain)
    }
}
