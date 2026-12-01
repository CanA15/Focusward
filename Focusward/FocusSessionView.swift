import SwiftUI

struct FocusSessionView: View {
    @Environment(FocuswardModel.self) private var model

    init() {}

    var body: some View {
        @Bindable var bindableModel = model

        Form {
            Section {
                ForEach(model.domains, id: \.self) { domain in
                    WebsiteRow(domain: domain, isLocked: model.isSessionActive) {
                        withAnimation(.snappy) { model.removeDomain(domain) }
                    }
                }

                if model.domains.isEmpty {
                    VStack(spacing: 4) {
                        Image(systemName: "globe")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(.secondary)
                            .padding(.bottom, 6)
                            .accessibilityHidden(true)
                        Text("No Blocked Websites")
                            .fontWeight(.semibold)
                        Text("Add a website to start a session.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                }

                AddWebsiteRow(
                    text: $bindableModel.draftDomain,
                    accessibilityLabel: "Website to block"
                ) {
                    withAnimation(.snappy) { model.addDraftDomain() }
                }
            } header: {
                // In a grouped form, only a section header can show content without a section background.
                VStack(spacing: 34) {
                    FocusHero()
                    HStack(alignment: .firstTextBaseline) {
                        Text("Blocked Websites")
                        Spacer()
                        Text(countText(model.domains.count, singular: "website"))
                            .font(.callout.weight(.regular))
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text(
                    model.isSessionActive
                        ? "You can add websites now. You can remove websites after the session ends."
                        : "Subdomains are blocked too. Blocking applies to Safari, and your settings stay on this Mac."
                )
            }

            if model.isSessionActive {
                Section {
                    EarlyEndControls()
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Focus Session")
    }
}

private struct FocusHero: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            if model.isSessionActive {
                activeContent
            } else {
                setupContent
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .font(.body.weight(.regular))
        .foregroundStyle(.primary)
        .animation(.smooth(duration: 0.35), value: model.isSessionActive)
        .animation(.smooth(duration: 0.3), value: model.usesCustomDuration)
    }

    private var setupContent: some View {
        Group {
            LargeTimeText(seconds: model.selectedDurationMinutes * 60, countsDown: false)

            TimelineView(.everyMinute) { context in
                Text(endText(for: context.date.addingTimeInterval(TimeInterval(model.selectedDurationMinutes * 60))))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 8)

            DurationPicker()
                .padding(.top, 22)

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
                }
                .padding(.top, 16)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            Button {
                withAnimation(.smooth(duration: 0.35)) { model.startSession() }
            } label: {
                Text("Start Session")
                    .fontWeight(.semibold)
                    .frame(minWidth: 124)
            }
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!model.canStartSession)
            .padding(.top, 22)
        }
    }

    private var activeContent: some View {
        Group {
            Label {
                Text("Blocking \(countText(model.domains.count, singular: "website")) in Safari")
            } icon: {
                Image(systemName: "shield.fill")
                    .foregroundStyle(.tint)
            }
            .font(.body.weight(.medium))
            .foregroundStyle(.secondary)

            TimelineView(.periodic(from: .now, by: 1)) { context in
                LargeTimeText(seconds: model.sessionSecondsLeft(at: context.date), countsDown: true)
            }
            .padding(.top, 12)

            if let end = model.sessionEnd {
                Text("\(endText(for: end)) · \(countText(model.redirectedTabCount, singular: "tab")) redirected")
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
        }
    }
}

private struct LargeTimeText: View {
    let seconds: Int
    let countsDown: Bool

    var body: some View {
        Text(countdownText(seconds: seconds))
            .font(.system(size: 80, weight: .thin).monospacedDigit())
            .tracking(-1.5)
            .contentTransition(.numericText(countsDown: countsDown))
            .animation(.snappy, value: seconds)
    }
}

private struct DurationPicker: View {
    @Environment(FocuswardModel.self) private var model

    private var selection: Binding<DurationOption> {
        Binding(
            get: { model.durationOption },
            set: { option in
                withAnimation(.snappy(duration: 0.3)) {
                    model.selectDuration(option)
                }
            }
        )
    }

    var body: some View {
        Picker("Session length", selection: selection) {
            ForEach(FocusDuration.presets, id: \.self) { minutes in
                Text(FocusDuration.compactLabel(totalMinutes: minutes))
                    .tag(DurationOption.preset(minutes))
            }
            Text("Custom")
                .tag(DurationOption.custom)
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .fixedSize()
    }
}

private struct EarlyEndControls: View {
    @Environment(FocuswardModel.self) private var model
    @State private var isConfirming = false

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("End Session Early")
                Text("You confirm, and then you hold a button for \(Int(HoldToConfirmButton.duration)) seconds.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("End Session…") { isConfirming = true }
                .buttonBorderShape(.capsule)
        }
        .sheet(isPresented: $isConfirming) {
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
