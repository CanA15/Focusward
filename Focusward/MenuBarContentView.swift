import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @Environment(FocuswardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let showMainWindow: () -> Void
    @State private var isConfirmingLimitsOff = false

    init(showMainWindow: @escaping () -> Void) {
        self.showMainWindow = showMainWindow
    }

    private var stateAnimation: Animation {
        reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.2)
    }

    private var dailyLimitsToggleBinding: Binding<Bool> {
        Binding(
            get: { model.dailyLimits.isActive },
            set: { active in
                if active {
                    isConfirmingLimitsOff = false
                    withAnimation(stateAnimation) {
                        model.setDailyLimitsActive(true)
                    }
                } else {
                    withAnimation(stateAnimation) {
                        isConfirmingLimitsOff = true
                    }
                }
            }
        )
    }

    private var topDailySites: [DailyLimitSite] {
        let sorted = model.dailyLimits.sites.sorted { lhs, rhs in
            let lhsRank = sitePriorityRank(lhs)
            let rhsRank = sitePriorityRank(rhs)
            if lhsRank != rhsRank { return lhsRank < rhsRank }
            return lhs.domain < rhs.domain
        }
        return Array(sorted.prefix(3))
    }

    private var statusText: String {
        if model.isSessionActive { return "Blocking" }
        if model.dailyLimits.isActive { return "Limits on" }
        return "Off"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
            StillnessDivider()
            sessionSection
            StillnessDivider()
            dailyLimitsSection
            StillnessDivider()
            footerSection
        }
        .frame(width: 300)
        .background(StillnessPopoverBackdrop())
        .onChange(of: model.dailyLimits.isActive) { _, isActive in
            if !isActive {
                isConfirmingLimitsOff = false
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        HStack(spacing: 8) {
            StillnessBrandBadge(size: 22)
            Text("Focusward")
                .font(StillnessFont.bodySemibold)
                .foregroundStyle(StillnessColor.ink)
            Spacer()
            StillnessStatusPill(text: statusText, isOn: model.isProtectionActive)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Block Session

    private var sessionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Block Session")
                Spacer()
                Text(countText(model.domains.count, singular: "website"))
            }
            .font(StillnessFont.caption)
            .foregroundStyle(StillnessColor.ink2)

            HStack(alignment: .center, spacing: 10) {
                // Only the countdown ticks; the button beside it never moves.
                TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                    let remaining = model.isSessionActive
                        ? model.sessionSecondsLeft(at: context.date)
                        : model.selectedDurationMinutes * 60
                    Text(countdownText(seconds: remaining))
                        .font(StillnessFont.clockSmall)
                        .tracking(-0.5)
                        .foregroundStyle(StillnessColor.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if model.isSessionActive {
                    StillnessHoldButton(
                        idleTitle: "Hold \(model.unlockFrictionDelay.rawValue) s",
                        holdingTitle: { "Keep holding · \($0) s" },
                        duration: model.unlockFrictionDelay.seconds,
                        compact: true,
                        onAbort: { model.recordFrictionSave() },
                        onComplete: {
                            model.endSessionEarly()
                        }
                    )
                    .fixedSize()
                } else {
                    StillnessButton(
                        title: "Start \(shortDurationText(minutes: model.selectedDurationMinutes))",
                        icon: "play.fill",
                        kind: .primary,
                        size: .small,
                        isEnabled: model.canStartSession
                    ) {
                        model.startSession()
                    }
                }
            }

            if model.isSessionActive {
                TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                    StillnessProgressBar(progress: model.sessionProgress(at: context.date) ?? 0)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Daily Limits

    private var dailyLimitsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Daily Limits")
                        .font(StillnessFont.bodySemibold)
                        .foregroundStyle(StillnessColor.ink)
                    Text(dailyLimitsSubtitle)
                        .font(StillnessFont.caption)
                        .foregroundStyle(StillnessColor.ink2)
                }

                Spacer()

                Toggle("Daily Limits", isOn: dailyLimitsToggleBinding)
                    .stillnessSwitch()
                    .disabled(!model.canActivateDailyLimits && !model.dailyLimits.isActive)
            }

            if isConfirmingLimitsOff && model.dailyLimits.isActive {
                HStack(spacing: 8) {
                    StillnessHoldButton(
                        idleTitle: "Hold \(model.unlockFrictionDelay.rawValue) s to turn off",
                        holdingTitle: { "Keep holding · \($0) s" },
                        duration: model.unlockFrictionDelay.seconds,
                        compact: true,
                        onAbort: { model.recordFrictionSave() },
                        onComplete: {
                            isConfirmingLimitsOff = false
                            withAnimation(stateAnimation) {
                                model.setDailyLimitsActive(false)
                            }
                        }
                    )

                    Spacer(minLength: 4)

                    StillnessButton(title: "Cancel", size: .small) {
                        withAnimation(stateAnimation) {
                            isConfirmingLimitsOff = false
                        }
                    }
                }
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.98, anchor: .top)))
            }

            if !topDailySites.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(topDailySites.enumerated()), id: \.element.id) { index, site in
                        PopoverSiteRow(site: site, masterActive: model.dailyLimits.isActive)
                            .overlay(alignment: .top) {
                                if index > 0 {
                                    StillnessDivider()
                                }
                            }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var dailyLimitsSubtitle: String {
        let limits = model.dailyLimits
        if limits.sites.isEmpty {
            return "No websites yet"
        }
        if !limits.isActive {
            return "Off"
        }
        return "\(countText(limits.enabledSites.count, singular: "website")) limited · \(limits.reachedSitesCount) used up"
    }

    private func sitePriorityRank(_ site: DailyLimitSite) -> Int {
        if site.activeBreak != nil { return 0 }
        if site.isEnabled && site.isReached { return 1 }
        if site.isEnabled { return 2 }
        return 3
    }

    // MARK: - Footer

    private var footerSection: some View {
        VStack(spacing: 0) {
            PopoverFooterButton(title: "Open Focusward", shortcut: "⌘O", action: showMainWindow)
                .keyboardShortcut("o", modifiers: .command)

            PopoverFooterButton(title: "Quit Focusward", shortcut: "⌘Q") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(5)
    }
}

private struct PopoverSiteRow: View {
    let site: DailyLimitSite
    let masterActive: Bool

    private var isEffectivelyActive: Bool { masterActive && site.isEnabled }

    var body: some View {
        HStack {
            Text(site.domain)
                .foregroundStyle(StillnessColor.ink)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            if !isEffectivelyActive {
                Text(masterActive ? "Paused" : "Off")
                    .foregroundStyle(StillnessColor.ink3)
            } else if let activeBreak = site.activeBreak {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(countdownText(seconds: activeBreak.secondsLeft(at: context.date)))
                        .fontWeight(.semibold)
                        .foregroundStyle(StillnessColor.accent)
                }
            } else if site.isReached {
                Text("Used up")
                    .fontWeight(.medium)
                    .foregroundStyle(StillnessColor.red)
            } else {
                Text("\(site.remainingMinutes)m left")
                    .foregroundStyle(StillnessColor.ink2)
            }
        }
        .font(StillnessFont.caption)
        .padding(.vertical, 5)
    }
}

private struct PopoverFooterButton: View {
    let title: String
    let shortcut: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .font(StillnessFont.bodyMedium)
                    .foregroundStyle(isHovered ? StillnessColor.onAccent : StillnessColor.ink)
                Spacer()
                Text(shortcut)
                    .font(StillnessFont.caption)
                    .foregroundStyle(isHovered ? StillnessColor.onAccent.opacity(0.75) : StillnessColor.ink3)
            }
            .padding(.horizontal, 9)
            .frame(height: 26)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? StillnessColor.accent : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
