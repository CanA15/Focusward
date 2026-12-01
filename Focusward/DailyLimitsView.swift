import SwiftUI

struct DailyLimitsView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var confirmation: DailyConfirmation?

    init() {}

    private var activeBinding: Binding<Bool> {
        Binding(
            get: { model.dailyLimits.isActive },
            set: { active in
                if active {
                    withAnimation(.snappy) { model.setDailyLimitsActive(true) }
                } else {
                    confirmation = .turnOff
                }
            }
        )
    }

    var body: some View {
        @Bindable var bindableModel = model

        Form {
            Section {
                Toggle(isOn: activeBinding) {
                    Text("Daily Limits")
                    Text("Listed websites stay blocked. A break opens one website for a set time.")
                }
                .toggleStyle(.switch)
                .disabled(!model.canActivateDailyLimits && !model.dailyLimits.isActive)

                LabeledContent("Status", value: model.dailyLimitsMessage)

                if model.dailyLimits.isActive {
                    LabeledContent("Redirected", value: countText(model.dailyRedirectedTabCount, singular: "tab"))
                }
            }

            Section {
                ForEach(model.dailyLimits.sites) { site in
                    DailyLimitRow(site: site) {
                        confirmation = .startBreak(domain: site.domain)
                    }
                }

                if !model.dailyLimits.isActive {
                    AddWebsiteRow(
                        text: $bindableModel.dailyDraftDomain,
                        accessibilityLabel: "Website for a daily limit"
                    ) {
                        withAnimation(.snappy) { model.addDailyDraftSite() }
                    } accessory: {
                        NumberStepper(
                            title: "Break time per day",
                            unit: "min",
                            value: model.dailyDraftAllowanceMinutes,
                            range: DailyLimits.allowanceRange,
                            step: 5,
                            onChange: model.setDailyDraftAllowanceMinutes
                        )
                    }
                }
            } header: {
                HStack(alignment: .firstTextBaseline) {
                    Text("Websites")
                    Spacer()
                    Text("Break time per day")
                        .font(.callout.weight(.regular))
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text(websitesFooter)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Daily Limits")
        .sheet(item: $confirmation) { confirmation in
            switch confirmation {
            case .startBreak(let domain):
                BreakRequestSheet(domain: domain)
            case .turnOff:
                ConfirmHoldAlertSheet(
                    confirmTitle: "Turn Off Daily Limits?",
                    holdTitle: "Hold to Turn Off Daily Limits",
                    holdButtonTitle: "Hold to Turn Off",
                    cancelTitle: "Keep On"
                ) {
                    Text("All listed websites open with no limit until you turn on Daily Limits again. A break in progress ends.")
                } onConfirm: {
                    withAnimation(.snappy) { model.setDailyLimitsActive(false) }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                model.refreshDailyLimits()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private var websitesFooter: String {
        if model.dailyLimits.isActive {
            return "Break time resets at midnight. Turn off Daily Limits to change the websites."
        }
        if !model.canActivateDailyLimits {
            return "Add a website to turn on Daily Limits. Each rule also applies to its subdomains."
        }
        return "Each rule also applies to its subdomains. Break time resets at midnight."
    }
}

private struct DailyLimitRow: View {
    @Environment(FocuswardModel.self) private var model
    let site: DailyLimitSite
    let onTakeBreak: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            WebsiteTileView(domain: site.domain)

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(site.domain)
                    if model.dailyLimits.isActive {
                        Text("\(site.allowanceMinutes) min")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                if let activeBreak = site.activeBreak {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        Text("On a break · \(countdownText(seconds: activeBreak.secondsLeft(at: context.date))) left")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.tint)
                            .monospacedDigit()
                    }
                } else {
                    Text(idleStatusText)
                        .font(.callout)
                        .foregroundStyle(isOutOfBreakTime ? Color.red : Color.secondary)
                }
                ProgressView(value: min(max(site.usedSeconds / site.allowanceSeconds, 0), 1))
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .controlSize(.small)
                    .tint(isOutOfBreakTime ? Color.red : Color.accentColor)
                    .frame(maxWidth: 260)
                    .padding(.top, 2)
                    .animation(.smooth, value: site.usedSeconds)
            }

            Spacer()

            if !model.dailyLimits.isActive {
                NumberStepper(
                    title: "Break time per day for \(site.domain)",
                    unit: "min",
                    value: site.allowanceMinutes,
                    range: DailyLimits.allowanceRange,
                    step: 5,
                    onChange: { model.updateDailyAllowance(for: site.domain, minutes: $0) }
                )
                RemoveButton(domain: site.domain, action: remove)
                    .opacity(isHovered ? 1 : 0)
            } else if site.activeBreak != nil {
                Button("End Break") {
                    withAnimation(.snappy) { model.endDailyBreak(for: site.domain) }
                }
                .buttonBorderShape(.capsule)
            } else {
                Button("Take a Break…", action: onTakeBreak)
                    .buttonBorderShape(.capsule)
                    .disabled(!model.canStartDailyBreak(for: site.domain))
            }
        }
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if !model.dailyLimits.isActive {
                Button("Remove \(site.domain)", role: .destructive, action: remove)
            }
        }
    }

    private var isOutOfBreakTime: Bool {
        site.activeBreak == nil && site.remainingMinutes == 0
    }

    private var idleStatusText: String {
        if model.dailyLimits.isActive, model.isBlockedBySession(site.domain) {
            return "Blocked by the focus session"
        }
        if site.remainingMinutes == 0 {
            return "No break time left today"
        }
        return "\(site.remainingMinutes) min left today"
    }

    private func remove() {
        withAnimation(.snappy) { model.removeDailyLimit(for: site.domain) }
    }
}

private enum DailyConfirmation: Identifiable {
    case startBreak(domain: String)
    case turnOff

    var id: String {
        switch self {
        case .startBreak(let domain): domain
        case .turnOff: "turnOff"
        }
    }
}

private struct BreakRequestSheet: View {
    private enum Step {
        case length
        case confirm
        case hold
    }

    @Environment(FocuswardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let domain: String
    @State private var step = Step.length
    @State private var breakMinutes: Int?
    @State private var failure: String?

    private var site: DailyLimitSite? {
        model.dailyLimits.site(for: domain)
    }

    private var breakLengthOptions: [Int] {
        site?.breakLengthOptions ?? []
    }

    private var selectedBreakMinutes: Int {
        if let breakMinutes, breakLengthOptions.contains(breakMinutes) {
            return breakMinutes
        }
        return site?.defaultBreakMinutes ?? 0
    }

    private var breakLengthSelection: Binding<Int> {
        Binding(
            get: { selectedBreakMinutes },
            set: { breakMinutes = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                WebsiteTileView(domain: domain, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.title3.weight(.bold))
                    Text("\(site?.remainingMinutes ?? 0) min of break time left today")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            switch step {
            case .length:
                lengthStep
            case .confirm:
                confirmStep
            case .hold:
                holdStep
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 22)
        .padding(.bottom, 20)
        .frame(width: 440)
    }

    private var title: String {
        switch step {
        case .length: "Take a Break from \(domain)"
        case .confirm: "Are You Sure?"
        case .hold: "Hold to Start the Break"
        }
    }

    private var afterBreakText: String {
        let minutesLeft = site?.remainingMinutes(afterBreakOf: selectedBreakMinutes) ?? 0
        return "After this break, you will have \(minutesLeft) min of break time left today."
    }

    private var lengthStep: some View {
        Group {
            VStack(alignment: .leading, spacing: 10) {
                Text("Break length")
                    .fontWeight(.semibold)
                Picker("Break length", selection: breakLengthSelection) {
                    ForEach(breakLengthOptions, id: \.self) { minutes in
                        Text(minutes == breakLengthOptions.last ? "All \(minutes) min" : "\(minutes) min")
                            .tag(minutes)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(afterBreakText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            confirmationButtons(cancelTitle: "Cancel", continueTitle: "Continue") {
                step = .confirm
            }
        }
    }

    private var confirmStep: some View {
        Group {
            if let site {
                VStack(alignment: .leading, spacing: 8) {
                    Text("You took \(breakCountText(site.breakCount)) on \(site.domain) today. You used \(site.usedMinutes) of \(site.allowanceMinutes) minutes.")
                    Text(afterBreakText)
                        .foregroundStyle(.secondary)
                }
            }

            confirmationButtons(cancelTitle: "Not Now", continueTitle: "Yes, Continue") {
                step = .hold
            }
        }
    }

    private var holdStep: some View {
        Group {
            VStack(spacing: 10) {
                HoldToConfirmButton(title: "Hold to Start Break", tint: .accentColor, action: startBreak)
                Text(HoldToConfirmButton.instruction)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if let failure {
                Text(failure)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private func confirmationButtons(
        cancelTitle: String,
        continueTitle: String,
        onContinue: @escaping () -> Void
    ) -> some View {
        HStack {
            Spacer()
            Button(cancelTitle, role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button(continueTitle, action: onContinue)
                .buttonStyle(.borderedProminent)
        }
    }

    private func startBreak() {
        do {
            try withAnimation(.snappy) {
                try model.startDailyBreak(for: domain, minutes: selectedBreakMinutes)
            }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }

    private func breakCountText(_ count: Int) -> String {
        switch count {
        case 0: "no breaks"
        case 1: "1 break"
        default: "\(count) breaks"
        }
    }
}
