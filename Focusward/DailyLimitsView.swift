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

    private var summarySubtitle: String {
        guard model.dailyLimits.isActive else {
            return "Listed websites stay blocked until you take a break."
        }
        var parts = [countText(model.dailyLimits.sites.count, singular: "website")]
        let activeBreakCount = model.dailyLimits.sitesOnBreak.count
        if activeBreakCount > 0 {
            parts.append("\(activeBreakCount) on a break")
        }
        if model.dailyRedirectedTabCount > 0 {
            parts.append("\(countText(model.dailyRedirectedTabCount, singular: "tab")) redirected")
        }
        parts.append("Resets at midnight")
        return parts.joined(separator: " · ")
    }

    private var noticeMessage: String? {
        let message = model.dailyLimitsMessage
        let routinePrefixes = ["Added ", "Updated ", "Removed "]
        let routineExact: Set<String> = [
            "Inactive",
            "Browser monitoring active",
            "Starting browser monitoring…"
        ]
        if routineExact.contains(message) || routinePrefixes.contains(where: { message.hasPrefix($0) }) || message.hasPrefix("Blocked ") {
            return nil
        }
        return message
    }

    var body: some View {
        @Bindable var bindableModel = model

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Daily Limits")
                            .font(.system(size: 22, weight: .medium))
                            .tracking(-0.4)
                            .foregroundStyle(FocuswardPalette.ink)
                        Text(summarySubtitle)
                            .font(.system(size: 12))
                            .foregroundStyle(FocuswardPalette.muted)
                    }
                    Spacer(minLength: 12)
                    Toggle("Daily Limits", isOn: activeBinding)
                        .labelsHidden()
                        .toggleStyle(MinimalToggleStyle())
                        .disabled(!model.canActivateDailyLimits && !model.dailyLimits.isActive)
                        .padding(.top, 4)
                }
                .padding(.bottom, 20)

                if let noticeMessage {
                    Text(noticeMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(FocuswardPalette.danger)
                        .padding(.bottom, 14)
                }

                HairlineRule()

                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Websites")
                        Spacer()
                        Text(model.dailyLimits.isActive ? "Break time left" : "Break time per day")
                    }
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.muted)
                    .padding(.top, 24)
                    .padding(.bottom, 8)

                    HairlineRule()

                    if model.dailyLimits.sites.isEmpty {
                        Text("No websites configured. Add a website to turn on Daily Limits.")
                            .font(.system(size: 13))
                            .foregroundStyle(FocuswardPalette.muted)
                            .padding(.vertical, 14)
                        HairlineRule()
                    } else {
                        ForEach(model.dailyLimits.sites) { site in
                            DailyLimitRow(site: site) {
                                confirmation = .startBreak(domain: site.domain)
                            }
                            HairlineRule()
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
                        HairlineRule()
                    }
                }

                Text(websitesFooter)
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.muted)
                    .padding(.top, 16)
            }
            .frame(maxWidth: 600, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.vertical, 28)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("")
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
            return "Turn off Daily Limits to add or edit websites."
        }
        return "Each rule also applies to its subdomains. Break time resets at midnight."
    }
}

private struct DailyLimitRow: View {
    @Environment(FocuswardModel.self) private var model
    let site: DailyLimitSite
    let onTakeBreak: () -> Void

    private var isOutOfBreakTime: Bool {
        site.activeBreak == nil && site.remainingMinutes == 0
    }

    private var remainingFraction: Double {
        guard site.allowanceSeconds > 0 else { return 0 }
        return min(max(1 - (site.usedSeconds / site.allowanceSeconds), 0), 1)
    }

    private var idleStatusText: String {
        if model.dailyLimits.isActive, model.isBlockedBySession(site.domain) {
            return "Blocked by the focus session"
        }
        if site.remainingMinutes == 0 {
            return "No break time left today"
        }
        return "\(site.remainingMinutes) of \(site.allowanceMinutes) min left"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(site.domain)
                        .font(.system(size: 14, weight: site.activeBreak != nil ? .medium : .regular))
                        .tracking(-0.2)
                        .foregroundStyle(isOutOfBreakTime && model.dailyLimits.isActive ? FocuswardPalette.muted : FocuswardPalette.ink)
                        .textSelection(.enabled)

                    if let activeBreak = site.activeBreak {
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            Text("On a break · \(countdownText(seconds: activeBreak.secondsLeft(at: context.date)))")
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(FocuswardPalette.activeDot)
                        }
                    } else {
                        Text(idleStatusText)
                            .font(.system(size: 12))
                            .foregroundStyle(FocuswardPalette.muted)
                    }
                }

                Spacer(minLength: 12)

                if !model.dailyLimits.isActive {
                    HStack(spacing: 10) {
                        NumberStepper(
                            title: "Break time per day for \(site.domain)",
                            unit: "min",
                            value: site.allowanceMinutes,
                            range: DailyLimits.allowanceRange,
                            step: 5,
                            onChange: { model.updateDailyAllowance(for: site.domain, minutes: $0) }
                        )
                        RemoveButton(domain: site.domain, action: remove)
                    }
                } else if site.activeBreak != nil {
                    Button("End break →") {
                        withAnimation(.snappy) { model.endDailyBreak(for: site.domain) }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FocuswardPalette.ink)
                } else if model.canStartDailyBreak(for: site.domain) {
                    Button("Take a break →", action: onTakeBreak)
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(FocuswardPalette.muted)
                } else {
                    Text("—")
                        .font(.system(size: 12))
                        .foregroundStyle(FocuswardPalette.faint)
                        .accessibilityHidden(true)
                }
            }

            if model.dailyLimits.isActive {
                HairlineProgressBar(
                    progress: remainingFraction,
                    fill: site.activeBreak != nil ? FocuswardPalette.activeDot : FocuswardPalette.ink
                )
                .animation(.smooth, value: remainingFraction)
            }
        }
        .padding(.vertical, 13)
        .contentShape(Rectangle())
        .contextMenu {
            if !model.dailyLimits.isActive {
                Button("Remove \(site.domain)", role: .destructive, action: remove)
            }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.system(size: 18, weight: .medium))
                .tracking(-0.3)
                .foregroundStyle(FocuswardPalette.ink)
            Text("\(site?.remainingMinutes ?? 0) min of break time left today")
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
                .padding(.top, 4)

            HairlineRule()
                .padding(.vertical, 18)

            switch step {
            case .length:
                lengthStep
            case .confirm:
                confirmStep
            case .hold:
                holdStep
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(FocuswardPalette.canvas)
    }

    private var title: String {
        switch step {
        case .length: "Take a break from \(domain)"
        case .confirm: "Are you sure?"
        case .hold: "Hold to start the break"
        }
    }

    private var afterBreakText: String {
        let minutesLeft = site?.remainingMinutes(afterBreakOf: selectedBreakMinutes) ?? 0
        return "After this break, you will have \(minutesLeft) min of break time left today."
    }

    private var lengthStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Break length")
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
                .padding(.bottom, 10)

            HStack(spacing: 18) {
                ForEach(breakLengthOptions, id: \.self) { minutes in
                    let isSelected = minutes == selectedBreakMinutes
                    let label = minutes == breakLengthOptions.last ? "All \(minutes) min" : "\(minutes) min"
                    Button {
                        breakMinutes = minutes
                    } label: {
                        Text(label)
                            .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? FocuswardPalette.ink : FocuswardPalette.muted)
                            .padding(.bottom, 8)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(isSelected ? FocuswardPalette.ink : .clear)
                                    .frame(height: 1.5)
                            }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            HairlineRule()

            Text(afterBreakText)
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
                .padding(.top, 12)
                .padding(.bottom, 22)

            confirmationButtons(cancelTitle: "Cancel", continueTitle: "Continue") {
                step = .confirm
            }
        }
    }

    private var confirmStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let site {
                Text("You took \(breakCountText(site.breakCount)) on \(site.domain) today. You used \(site.usedMinutes) of \(site.allowanceMinutes) minutes.")
                    .font(.system(size: 13))
                    .foregroundStyle(FocuswardPalette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(afterBreakText)
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.muted)
                    .padding(.top, 8)
                    .padding(.bottom, 22)
            }

            confirmationButtons(cancelTitle: "Not Now", continueTitle: "Yes, Continue") {
                step = .hold
            }
        }
    }

    private var holdStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            HoldToConfirmButton(
                title: "Hold to Start Break",
                tint: FocuswardPalette.buttonBackground,
                foreground: FocuswardPalette.buttonForeground,
                action: startBreak
            )
            Text(HoldToConfirmButton.instruction)
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
                .fixedSize(horizontal: false, vertical: true)

            if let failure {
                Text(failure)
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.danger)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(FocuswardPalette.muted)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.top, 4)
        }
    }

    private func confirmationButtons(
        cancelTitle: String,
        continueTitle: String,
        onContinue: @escaping () -> Void
    ) -> some View {
        HStack {
            Button(cancelTitle, role: .cancel) { dismiss() }
                .buttonStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(FocuswardPalette.muted)
                .keyboardShortcut(.cancelAction)
            Spacer()
            Button(action: onContinue) {
                Text(continueTitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(FocuswardPalette.buttonForeground)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 8)
                    .background(FocuswardPalette.buttonBackground, in: Capsule())
            }
            .buttonStyle(.plain)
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
