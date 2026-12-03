import SwiftUI

struct FocusSessionView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var isConfirmingEarlyEnd = false

    init() {}

    var body: some View {
        @Bindable var bindableModel = model

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SurfaceCard(cornerRadius: 16, horizontalPadding: 24, verticalPadding: 22) {
                    FocusHero()
                }

                SurfaceCard(cornerRadius: 16, horizontalPadding: 22, verticalPadding: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Blocked Websites")
                                .font(.system(size: 12, weight: .medium))
                            Spacer()
                            Text("\(model.domains.count)")
                                .font(.system(size: 12).monospacedDigit())
                        }
                        .foregroundStyle(FocuswardPalette.muted)
                        .padding(.bottom, 10)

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
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Text(
                        model.isSessionActive
                            ? "You can remove websites after the session ends."
                            : "Subdomains are blocked too. Everything stays on this Mac."
                    )
                    .font(.system(size: 11.5))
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
                .frame(minHeight: 16)
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: 604, alignment: .leading)
            .padding(.horizontal, 36)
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
    private static let headerHeight: CGFloat = 22
    private static let bottomControlHeight: CGFloat = 36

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
            HStack(alignment: .center) {
                Text("Focus Session")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FocuswardPalette.ink)
                Spacer()
                TimelineView(.everyMinute) { context in
                    Text(endText(for: context.date.addingTimeInterval(TimeInterval(model.selectedDurationMinutes * 60))))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(FocuswardPalette.muted)
                }
            }
            .frame(minHeight: Self.headerHeight)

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
                        .padding(.vertical, 9.5)
                        .background(FocuswardPalette.buttonBackground, in: Capsule())
                        .shadow(color: FocuswardPalette.buttonShadow, radius: 10, y: 4)
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .keyboardShortcut(.return, modifiers: .command)
                .help("Start Session (⌘Return)")
                .disabled(!model.canStartSession)
                .opacity(model.canStartSession ? 1 : 0.32)
                .padding(.bottom, 6)
            }
            .padding(.top, 14)
            .padding(.bottom, 20)

            DurationPicker()
                .frame(minHeight: Self.bottomControlHeight)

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
                .padding(.top, 16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var activeContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                StatusPill(
                    text: "Blocking \(countText(model.domains.count, singular: "website"))",
                    isActive: true
                )
                Spacer()
                if let end = model.sessionEnd {
                    Text(endText(for: end))
                        .font(.system(size: 12).monospacedDigit())
                        .foregroundStyle(FocuswardPalette.muted)
                }
            }
            .frame(minHeight: Self.headerHeight)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                VStack(alignment: .leading, spacing: 0) {
                    LargeTimeText(seconds: model.sessionSecondsLeft(at: context.date), countsDown: true)
                        .padding(.top, 14)
                        .padding(.bottom, 20)

                    VStack(alignment: .leading, spacing: 10) {
                        HairlineProgressBar(progress: model.sessionProgress(at: context.date) ?? 0)

                        HStack(alignment: .firstTextBaseline) {
                            if let start = model.sessionStart {
                                Text(shortTimeText(for: start))
                                    .monospacedDigit()
                            }
                            Spacer()
                            Text("\(countText(model.redirectedTabCount, singular: "tab")) redirected")
                                .monospacedDigit()
                            Spacer()
                            if let end = model.sessionEnd {
                                Text(shortTimeText(for: end))
                                    .monospacedDigit()
                            }
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(FocuswardPalette.muted)
                    }
                    .frame(minHeight: Self.bottomControlHeight, alignment: .center)
                }
            }
        }
    }
}

private struct LargeTimeText: View {
    let seconds: Int
    let countsDown: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            Text("00:00")
                .font(.system(size: 62, weight: .light).monospacedDigit())
                .tracking(-2.2)
                .hidden()
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            Text(countdownText(seconds: seconds))
                .font(.system(size: 62, weight: .light).monospacedDigit())
                .tracking(-2.2)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .foregroundStyle(FocuswardPalette.ink)
                .contentTransition(.numericText(countsDown: countsDown))
                .animation(.snappy, value: seconds)
        }
    }
}

private struct DurationPicker: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        HStack(spacing: 4) {
            ForEach(FocusDuration.presets, id: \.self) { minutes in
                optionButton(
                    title: FocusDuration.compactLabel(totalMinutes: minutes),
                    option: .preset(minutes)
                )
            }
            optionButton(title: "Custom", option: .custom)
        }
        .padding(3.5)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(FocuswardPalette.segmentTrack)
        )
    }

    private func optionButton(title: String, option: DurationOption) -> some View {
        let isSelected = model.durationOption == option
        return Button {
            withAnimation(.snappy(duration: 0.22)) {
                model.selectDuration(option)
            }
        } label: {
            StableWeightText(
                text: title,
                size: 12.5,
                weight: isSelected ? .medium : .regular,
                tracking: -0.15,
                monospacedDigit: true,
                alignment: .center
            )
            .lineLimit(1)
            .foregroundStyle(isSelected ? FocuswardPalette.ink : FocuswardPalette.muted)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6.5)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(FocuswardPalette.segmentSelected)
                            .shadow(color: FocuswardPalette.segmentShadow, radius: 3, y: 1)
                    }
                }
                .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
