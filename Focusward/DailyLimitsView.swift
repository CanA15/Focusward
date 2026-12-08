import SwiftUI

struct DailyLimitsView: View {
    @Environment(FocuswardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var newSiteText = ""
    @State private var confirmation: DailyConfirmation?

    private var activeBinding: Binding<Bool> {
        Binding(
            get: { model.dailyLimits.isActive },
            set: { active in
                if active {
                    withAnimation(stateAnimation) { model.setDailyLimitsActive(true) }
                } else {
                    confirmation = .turnOff
                }
            }
        )
    }

    private var stateAnimation: Animation {
        reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.2)
    }

    private var noticeMessage: String? {
        let message = model.dailyLimitsMessage
        let routinePrefixes = ["Added ", "Updated ", "Removed ", "Enabled ", "Paused ", "Blocked "]
        let routineExact: Set<String> = ["Inactive", "Browser monitoring active", "Starting browser monitoring…"]
        if routineExact.contains(message) || routinePrefixes.contains(where: { message.hasPrefix($0) }) {
            return nil
        }
        return message
    }

    private var footerCaption: String {
        let limits = model.dailyLimits
        if limits.isActive {
            let count = "\(countText(limits.enabledSites.count, singular: "website")) limited"
            let usedUp = limits.reachedSitesCount > 0 ? " · \(limits.reachedSitesCount) used up" : ""
            return "\(count)\(usedUp) · Turn off to edit (\(model.unlockFrictionDelay.rawValue)s hold)"
        }
        if limits.sites.isEmpty {
            return "Add a website to set a daily allowance. Includes subdomains."
        }
        return "Set 0m to block a website all day. Includes subdomains."
    }

    var body: some View {
        StillnessPage {
            StillnessPageHeader(
                title: "Daily Limits",
                subtitle: "Set a daily allowance for each website. Resets at midnight."
            ) {
                HStack(spacing: 8) {
                    Text(model.dailyLimits.isActive ? "On" : "Off")
                        .font(StillnessFont.body)
                        .foregroundStyle(StillnessColor.ink2)
                    Toggle("Daily Limits", isOn: activeBinding)
                        .stillnessSwitch()
                        .disabled(!model.canActivateDailyLimits && !model.dailyLimits.isActive)
                }
            }

            limitsGroup
            StillnessCaption(text: noticeMessage ?? footerCaption, isWarning: noticeMessage != nil)
        }
        .animation(stateAnimation, value: model.dailyLimits.isActive)
        .sheet(item: $confirmation) { confirmation in
            switch confirmation {
            case .startBreak(let domain):
                BreakRequestSheet(domain: domain)
            case .turnOff:
                TurnOffDailyLimitsSheet(
                    holdDuration: model.unlockFrictionDelay.seconds,
                    onAbort: { model.recordFrictionSave() },
                    onConfirm: {
                        withAnimation(stateAnimation) { model.setDailyLimitsActive(false) }
                    }
                )
            }
        }
        .task {
            while !Task.isCancelled {
                model.refreshDailyLimits()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private var limitsGroup: some View {
        StillnessGroup {
            VStack(spacing: 0) {
                ForEach(Array(model.dailyLimits.sites.enumerated()), id: \.element.id) { index, site in
                    DailyLimitRow(site: site) {
                        confirmation = .startBreak(domain: site.domain)
                    } onRemove: {
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                            model.removeDailyLimit(for: site.domain)
                        }
                    }
                    .stillnessRowDivider(index > 0)
                    .transition(StillnessMotion.rowTransition(reduceMotion: reduceMotion))
                }

                if !model.dailyLimits.isActive {
                    StillnessAddSiteRow(
                        text: $newSiteText,
                        placeholder: "Add a website, like instagram.com",
                        canSubmit: DomainMatcher.normalizeRule(newSiteText) != nil
                    ) {
                        addSite()
                    }
                    .stillnessRowDivider(!model.dailyLimits.sites.isEmpty)
                    .transition(.opacity)
                }
            }
        }
    }

    private func addSite() {
        var added = false
        withAnimation(reduceMotion ? nil : StillnessMotion.easeOut(0.22)) {
            added = model.addDailySite(newSiteText)
        }
        if added { newSiteText = "" }
    }
}

// MARK: - Daily Limit Row

private struct DailyLimitRow: View {
    @Environment(FocuswardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let site: DailyLimitSite
    let onTakeBreak: () -> Void
    let onRemove: () -> Void
    @State private var isHovered = false

    private var isMasterActive: Bool { model.dailyLimits.isActive }
    private var isEffectivelyActive: Bool { isMasterActive && site.isEnabled }
    private var isReached: Bool { isEffectivelyActive && site.isReached }
    private var isOnBreak: Bool { site.activeBreak != nil }
    private var swapTransition: AnyTransition { StillnessMotion.swapTransition(reduceMotion: reduceMotion) }

    private var usedRatio: Double {
        if site.allowanceMinutes == 0 { return isEffectivelyActive ? 1.0 : 0.0 }
        return min(max(site.usedSeconds / site.allowanceSeconds, 0), 1)
    }

    private var barFill: Color {
        if isOnBreak && isEffectivelyActive { return StillnessColor.accent }
        return isReached ? StillnessColor.red : StillnessColor.ink3
    }

    var body: some View {
        HStack(spacing: 11) {
            StillnessDomainLabel(domain: site.domain, isDimmed: !site.isEnabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 5) {
                statusReadout
                    .lineLimit(1)
                    .transition(swapTransition)
                    .id(statusIdentity)
                StillnessProgressBar(progress: usedRatio, fill: barFill)
            }
            .frame(width: 150)

            actionSlot
                .frame(width: 112, alignment: .trailing)

            if !isMasterActive {
                StillnessHoverRemoveButton(domain: site.domain, isRowHovered: isHovered, action: onRemove)
                    .transition(.opacity)

                Toggle(
                    "Limit \(site.domain)",
                    isOn: Binding(get: { site.isEnabled }, set: { model.setDailySiteEnabled($0, for: site.domain) })
                )
                .stillnessSwitch()
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : StillnessMotion.easeOut(0.2), value: isOnBreak)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 50)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if !isMasterActive {
                Button("Remove \(site.domain)", role: .destructive, action: onRemove)
            }
        }
    }

    /// Changes whenever the readout switches to a different kind of status, so the swap can blur across.
    private var statusIdentity: String {
        if !isMasterActive { return "editing" }
        if !site.isEnabled { return "paused" }
        if isOnBreak { return "break" }
        if model.isBlockedBySession(site.domain) { return "session" }
        return isReached ? "reached" : "left"
    }

    @ViewBuilder
    private var statusReadout: some View {
        if isEffectivelyActive, let activeBreak = site.activeBreak {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("On break · \(countdownText(seconds: activeBreak.secondsLeft(at: context.date)))")
                    .font(StillnessFont.captionSemibold)
                    .foregroundStyle(StillnessColor.accent)
            }
        } else {
            let status: (text: String, font: Font, color: Color) = {
                if !isMasterActive {
                    return (
                        "\(min(site.usedMinutes, site.allowanceMinutes)) of \(site.allowanceMinutes)m used",
                        StillnessFont.caption, StillnessColor.ink2
                    )
                }
                if !site.isEnabled { return ("Paused", StillnessFont.caption, StillnessColor.ink2) }
                if model.isBlockedBySession(site.domain) {
                    return ("Blocked by session", StillnessFont.caption, StillnessColor.ink2)
                }
                if isReached { return ("Used up today", StillnessFont.captionMedium, StillnessColor.red) }
                return ("\(site.remainingMinutes)m left", StillnessFont.caption, StillnessColor.ink2)
            }()
            Text(status.text).font(status.font).foregroundStyle(status.color)
        }
    }

    @ViewBuilder
    private var actionSlot: some View {
        Group {
            if !isMasterActive {
                StillnessStepper(
                    valueText: "\(site.allowanceMinutes)m",
                    canDecrease: site.allowanceMinutes > DailyLimits.allowanceRange.lowerBound,
                    canIncrease: site.allowanceMinutes < DailyLimits.allowanceRange.upperBound,
                    decreaseLabel: "Less time for \(site.domain)",
                    increaseLabel: "More time for \(site.domain)",
                    onDecrease: { model.stepDailyAllowance(for: site.domain, deltaMinutes: -5) },
                    onIncrease: { model.stepDailyAllowance(for: site.domain, deltaMinutes: 5) }
                )
                .transition(swapTransition)
            } else if site.isEnabled && isOnBreak {
                StillnessButton(title: "End break", size: .small) {
                    withAnimation(reduceMotion ? nil : StillnessMotion.easeOut(0.2)) {
                        model.endDailyBreak(for: site.domain)
                    }
                }
                .transition(swapTransition)
            } else if model.canStartDailyBreak(for: site.domain) {
                StillnessButton(title: "Take a break", kind: .soft, size: .small, action: onTakeBreak)
                    .transition(swapTransition)
            } else if isReached {
                Text("Back tomorrow")
                    .font(StillnessFont.caption)
                    .foregroundStyle(StillnessColor.ink2)
                    .transition(swapTransition)
            }
        }
    }
}

// MARK: - Confirmation Sheets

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

private struct TurnOffDailyLimitsSheet: View {
    @Environment(\.dismiss) private var dismiss
    let holdDuration: TimeInterval
    let onAbort: () -> Void
    let onConfirm: () -> Void

    var body: some View {
        StillnessSheet(
            title: "Turn off Daily Limits?",
            subtitle: "Limited websites will be unblocked until you turn limits back on. Active breaks will end."
        ) {
            HStack(spacing: 8) {
                StillnessHoldButton(
                    idleTitle: "Hold \(max(1, Int(holdDuration.rounded())))s to turn off",
                    duration: holdDuration,
                    onAbort: onAbort,
                    onComplete: {
                        onConfirm()
                        dismiss()
                    }
                )

                Spacer()

                Button("Keep limits on", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
            }
        }
    }
}

private struct BreakRequestSheet: View {
    private enum Step { case length, hold }

    @Environment(FocuswardModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let domain: String
    @State private var step = Step.length
    @State private var breakMinutes: Int?
    @State private var failure: String?

    private var site: DailyLimitSite? { model.dailyLimits.site(for: domain) }
    private var breakLengthOptions: [Int] { site?.breakLengthOptions ?? [] }

    private var selectedBreakMinutes: Int {
        if let breakMinutes, breakLengthOptions.contains(breakMinutes) { return breakMinutes }
        return site?.defaultBreakMinutes ?? 0
    }

    var body: some View {
        StillnessSheet(
            title: "Take a break on \(domain)",
            subtitle: "\(site?.remainingMinutes ?? 0)m left today",
            truncateTitle: true
        ) {
            switch step {
            case .length: lengthStep
            case .hold: holdStep
            }
        }
    }

    private var lengthStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            StillnessSegmentedControl(
                options: breakLengthOptions,
                selection: selectedBreakMinutes,
                label: { $0 == breakLengthOptions.last ? "All \($0)m" : "\($0)m" },
                fillsWidth: true
            ) { breakMinutes = $0 }

            let remainingAfter = site?.remainingMinutes(afterBreakOf: selectedBreakMinutes) ?? 0
            Text(
                remainingAfter == 0
                    ? "No time left today after this break." : "\(remainingAfter)m left after this break."
            )
            .font(StillnessFont.caption)
            .foregroundStyle(StillnessColor.ink2)

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)

                Button("Continue") { step = .hold }
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedBreakMinutes == 0 || model.isBlockedBySession(domain))
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
                    .tint(StillnessColor.accent)
            }
            .padding(.top, 4)
        }
    }

    private var holdStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let site {
                let history =
                    site.breakCount == 0
                    ? "First break today."
                    : "\(countText(site.breakCount, singular: "break")) taken today."
                Text("Unblocks \(site.domain) for \(selectedBreakMinutes)m. \(history)")
                    .font(StillnessFont.body)
                    .foregroundStyle(StillnessColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                StillnessHoldButton(
                    idleTitle: "Hold 5s to start break",
                    duration: 5,
                    onAbort: { model.recordFrictionSave() },
                    onComplete: startBreak
                )

                Spacer()

                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)
            }

            if let failure {
                Text(failure)
                    .font(StillnessFont.caption)
                    .foregroundStyle(StillnessColor.red)
            }
        }
    }

    private func startBreak() {
        do {
            try withAnimation(StillnessMotion.easeOut(0.2)) {
                try model.startDailyBreak(for: domain, minutes: selectedBreakMinutes)
            }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
