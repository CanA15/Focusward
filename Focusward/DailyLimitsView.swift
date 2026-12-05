import SwiftUI

struct DailyLimitsView: View {
    @Environment(FocuswardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var newSiteText = ""
    @State private var confirmation: DailyConfirmation?

    init() {}

    private var activeBinding: Binding<Bool> {
        Binding(
            get: { model.dailyLimits.isActive },
            set: { active in
                if active {
                    withAnimation(stateAnimation) {
                        model.setDailyLimitsActive(true)
                    }
                } else {
                    confirmation = .turnOff
                }
            }
        )
    }

    private var stateAnimation: Animation {
        reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.2)
    }

    private var canAddSite: Bool {
        !model.dailyLimits.isActive && DomainMatcher.normalizeRule(newSiteText) != nil
    }

    private var noticeMessage: String? {
        let message = model.dailyLimitsMessage
        let routinePrefixes = ["Added ", "Updated ", "Removed ", "Enabled ", "Paused ", "Blocked "]
        let routineExact: Set<String> = [
            "Inactive",
            "Browser monitoring active",
            "Starting browser monitoring…",
        ]
        if routineExact.contains(message) || routinePrefixes.contains(where: { message.hasPrefix($0) }) {
            return nil
        }
        return message
    }

    private var footerCaption: String {
        let limits = model.dailyLimits
        if limits.isActive {
            return "\(countText(limits.enabledSites.count, singular: "website")) limited · \(limits.reachedSitesCount) used up · Turn off to edit, takes a \(model.unlockFrictionDelay.rawValue) s hold"
        }
        if limits.sites.isEmpty {
            return "Add a website to give it a daily allowance. Subdomains count too."
        }
        return "Limits are off. Adjust each allowance, then turn them back on. 0m keeps a website blocked all day."
    }

    var body: some View {
        StillnessPage {
            StillnessPageHeader(
                title: "Daily Limits",
                subtitle: "A little time per site, then it stays blocked until midnight."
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
                        withAnimation(stateAnimation) {
                            model.setDailyLimitsActive(false)
                        }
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

    // MARK: - List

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
                    .overlay(alignment: .top) {
                        if index > 0 {
                            StillnessDivider(leadingInset: 53)
                                .padding(.trailing, 14)
                        }
                    }
                    .transition(rowTransition)
                }

                if !model.dailyLimits.isActive {
                    StillnessAddSiteRow(
                        text: $newSiteText,
                        placeholder: "Add a website, like instagram.com",
                        canSubmit: canAddSite
                    ) {
                        addSite()
                    }
                    .overlay(alignment: .top) {
                        if !model.dailyLimits.sites.isEmpty {
                            StillnessDivider(leadingInset: 53)
                                .padding(.trailing, 14)
                        }
                    }
                    .transition(.opacity)
                }
            }
        }
    }

    private var rowTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .asymmetric(
                insertion: .opacity.combined(with: .scale(scale: 0.98, anchor: .top)),
                removal: .opacity
            )
    }

    private func addSite() {
        guard !model.dailyLimits.isActive else { return }
        model.dailyDraftDomain = newSiteText
        let beforeCount = model.dailyLimits.sites.count
        withAnimation(reduceMotion ? nil : StillnessMotion.easeOut(0.22)) {
            model.addDailyDraftSite()
        }
        if model.dailyLimits.sites.count > beforeCount {
            newSiteText = ""
        }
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
    @FocusState private var isRemoveFocused: Bool

    private var isMasterActive: Bool { model.dailyLimits.isActive }
    private var isEffectivelyActive: Bool { isMasterActive && site.isEnabled }
    private var isReached: Bool { isEffectivelyActive && site.isReached }
    private var isOnBreak: Bool { site.activeBreak != nil }

    private var usedRatio: Double {
        if site.allowanceMinutes == 0 {
            return isEffectivelyActive ? 1.0 : 0.0
        }
        return min(max(site.usedSeconds / site.allowanceSeconds, 0), 1)
    }

    private var barFill: Color {
        if isOnBreak && isEffectivelyActive {
            return StillnessColor.accent
        }
        if isReached {
            return StillnessColor.red
        }
        return StillnessColor.ink3
    }

    private var swapTransition: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.blurReplace)
    }

    private var siteToggleBinding: Binding<Bool> {
        Binding(
            get: { site.isEnabled },
            set: { enabled in
                model.setDailySiteEnabled(enabled, for: site.domain)
            }
        )
    }

    var body: some View {
        HStack(spacing: 11) {
            MonogramTile(domain: site.domain, isDimmed: !site.isEnabled)

            Text(site.domain)
                .font(StillnessFont.bodyMedium)
                .foregroundStyle(StillnessColor.ink)
                .opacity(site.isEnabled ? 1 : 0.45)
                .lineLimit(1)
                .truncationMode(.tail)
                .textSelection(.enabled)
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
                StillnessIconButton(symbol: "xmark", accessibilityLabel: "Remove \(site.domain)", action: onRemove)
                    .focused($isRemoveFocused)
                    .opacity(isHovered || isRemoveFocused ? 1 : 0)
                    .allowsHitTesting(isHovered)
                    .animation(.easeOut(duration: 0.12), value: isHovered || isRemoveFocused)
                    .transition(.opacity)

                Toggle("Limit \(site.domain)", isOn: siteToggleBinding)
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
        if isReached { return "reached" }
        return "left"
    }

    @ViewBuilder
    private var statusReadout: some View {
        if !isMasterActive {
            Text("\(min(site.usedMinutes, site.allowanceMinutes)) of \(site.allowanceMinutes)m used")
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
        } else if !site.isEnabled {
            Text("Paused")
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
        } else if let activeBreak = site.activeBreak {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("On break · \(countdownText(seconds: activeBreak.secondsLeft(at: context.date)))")
                    .font(StillnessFont.captionSemibold)
                    .foregroundStyle(StillnessColor.accent)
            }
        } else if model.isBlockedBySession(site.domain) {
            Text("Blocked by session")
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
        } else if isReached {
            Text("Used up today")
                .font(StillnessFont.captionMedium)
                .foregroundStyle(StillnessColor.red)
        } else {
            Text("\(site.remainingMinutes)m left")
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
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

    private var seconds: Int { max(1, Int(holdDuration.rounded())) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Turn off Daily Limits?")
                    .font(StillnessFont.sheetTitle)
                    .foregroundStyle(StillnessColor.ink)
                Text("Every listed website opens with no limit until you turn them back on. A break in progress ends.")
                    .font(StillnessFont.body)
                    .foregroundStyle(StillnessColor.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                StillnessHoldButton(
                    idleTitle: "Hold \(seconds) s to turn off",
                    holdingTitle: { "Keep holding · \($0) s" },
                    duration: holdDuration,
                    onAbort: onAbort,
                    onComplete: {
                        onConfirm()
                        dismiss()
                    }
                )

                Spacer()

                Button("Keep Limits On", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 400)
        .background(StillnessColor.window)
    }
}

private struct BreakRequestSheet: View {
    private enum Step {
        case length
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
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Take a break on \(domain)")
                    .font(StillnessFont.sheetTitle)
                    .foregroundStyle(StillnessColor.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text("\(site?.remainingMinutes ?? 0)m left today")
                    .font(StillnessFont.body)
                    .foregroundStyle(StillnessColor.ink2)
            }

            switch step {
            case .length:
                lengthStep
            case .hold:
                holdStep
            }
        }
        .padding(20)
        .frame(width: 400)
        .background(StillnessColor.window)
    }

    private var lengthStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            StillnessSegmentedControl(
                options: breakLengthOptions,
                selection: selectedBreakMinutes,
                label: { minutes in
                    minutes == breakLengthOptions.last ? "All \(minutes)m" : "\(minutes)m"
                },
                fillsWidth: true
            ) { chosen in
                breakMinutes = chosen
            }

            let leftAfter = site?.remainingMinutes(afterBreakOf: selectedBreakMinutes) ?? 0
            Text("\(leftAfter)m will be left after this break.")
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)

                Button("Continue") {
                    step = .hold
                }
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
                Text("Opens \(site.domain) for \(selectedBreakMinutes)m. \(site.breakCount == 0 ? "First break today." : "\(countText(site.breakCount, singular: "break")) so far today.")")
                    .font(StillnessFont.body)
                    .foregroundStyle(StillnessColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 8) {
                StillnessHoldButton(
                    idleTitle: "Hold 5 s to start break",
                    holdingTitle: { "Keep holding · \($0) s" },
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
