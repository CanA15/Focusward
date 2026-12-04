import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @Environment(FocuswardModel.self) private var model
    let showMainWindow: () -> Void
    @State private var isConfirmingLimitsOff = false

    init(showMainWindow: @escaping () -> Void) {
        self.showMainWindow = showMainWindow
    }

    private var dailyLimitsToggleBinding: Binding<Bool> {
        Binding(
            get: { model.dailyLimits.isActive },
            set: { active in
                if active {
                    isConfirmingLimitsOff = false
                    withAnimation(.easeOut(duration: 0.15)) {
                        model.setDailyLimitsActive(true)
                    }
                } else {
                    withAnimation(.easeOut(duration: 0.15)) {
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

    private var compactStartLabel: String {
        let comps = FocusDuration.components(totalMinutes: model.selectedDurationMinutes)
        if comps.hours > 0 && comps.minutes > 0 {
            return "Start \(comps.hours)h \(comps.minutes)m"
        }
        if comps.hours > 0 {
            return "Start \(comps.hours)h"
        }
        return "Start \(comps.minutes)m"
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
        .frame(width: 320)
        .background(StillnessPopoverBackdrop())
        .onChange(of: model.dailyLimits.isActive) { _, isActive in
            if !isActive {
                isConfirmingLimitsOff = false
            }
        }
    }

    // MARK: - Top App Header

    private var headerSection: some View {
        HStack(spacing: 8) {
            StillnessBrandBadge(size: 24)
            Text("Focusward")
                .font(StillnessFont.titleSm)
                .foregroundStyle(StillnessColor.onSurface)

            Spacer()

            HStack(spacing: 6) {
                Circle()
                    .fill(model.isProtectionActive ? StillnessColor.liveDot : StillnessColor.outline)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(model.isProtectionActive ? "Active" : "Ready")
                    .font(StillnessFont.labelSm)
                    .lineLimit(1)
            }
            .foregroundStyle(
                model.isProtectionActive
                    ? StillnessColor.onSecondaryContainer
                    : StillnessColor.onSurfaceVariant
            )
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(
                model.isProtectionActive
                    ? StillnessColor.secondaryContainer
                    : StillnessColor.surfaceContainer,
                in: Capsule()
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(StillnessColor.popoverHeaderFill)
    }

    // MARK: - Block Session Section

    private var sessionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("BLOCK SESSION")
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)

                Spacer()

                Text("\(countText(model.domains.count, singular: "website")) \(model.isSessionActive ? "blocked" : "queued")")
                    .font(StillnessFont.bodySm.monospacedDigit())
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }

            HStack(alignment: .center, spacing: 10) {
                // Only the countdown text ticks; the Hold/Start button stays static and never shifts.
                TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                    let remaining = model.isSessionActive
                        ? model.sessionSecondsLeft(at: context.date)
                        : model.selectedDurationMinutes * 60

                    Text(countdownText(seconds: remaining))
                        .font(StillnessFont.monoHeadline)
                        .foregroundStyle(StillnessColor.onSurface)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if model.isSessionActive {
                    StillnessHoldButton(
                        idleTitle: "Hold \(model.unlockFrictionDelay.label)",
                        holdingTitle: { "\($0)s…" },
                        duration: model.unlockFrictionDelay.seconds,
                        compact: true,
                        onAbort: { model.recordFrictionSave() },
                        onComplete: {
                            withAnimation(.easeOut(duration: 0.15)) {
                                model.endSessionEarly()
                            }
                        }
                    )
                    .fixedSize(horizontal: true, vertical: false)
                } else {
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) {
                            model.startSession()
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 11, weight: .semibold))
                            Text(compactStartLabel)
                                .font(StillnessFont.labelMd.monospacedDigit())
                        }
                        .foregroundStyle(StillnessColor.onPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                                .fill(StillnessColor.primary)
                        )
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .disabled(!model.canStartSession)
                    .opacity(model.canStartSession ? 1 : 0.4)
                }
            }

            TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                let progress = model.isSessionActive
                    ? (model.sessionProgress(at: context.date) ?? 0)
                    : 0
                StillnessProgressBar(progress: progress, fill: StillnessColor.accent, height: 6)
                    .opacity(model.isSessionActive ? 1 : 0.4)
            }
        }
        .padding(14)
    }

    // MARK: - Daily Limits Quick Toggle + Top Sites

    private var dailyLimitsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Daily Limits")
                        .font(StillnessFont.labelMd)
                        .foregroundStyle(StillnessColor.onSurface)

                    Text(dailyLimitsSubtitle)
                        .font(StillnessFont.bodySm.monospacedDigit())
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                }

                Spacer()

                Toggle("Toggle daily limits", isOn: dailyLimitsToggleBinding)
                    .labelsHidden()
                    .toggleStyle(StillnessToggleStyle())
                    .disabled(!model.canActivateDailyLimits && !model.dailyLimits.isActive)
            }

            if isConfirmingLimitsOff && model.dailyLimits.isActive {
                HStack(spacing: 8) {
                    StillnessHoldButton(
                        idleTitle: "Hold \(model.unlockFrictionDelay.label) to Pause",
                        holdingTitle: { "Holding… \($0)s" },
                        duration: model.unlockFrictionDelay.seconds,
                        compact: true,
                        onAbort: { model.recordFrictionSave() },
                        onComplete: {
                            isConfirmingLimitsOff = false
                            withAnimation(.easeOut(duration: 0.15)) {
                                model.setDailyLimitsActive(false)
                            }
                        }
                    )

                    Spacer(minLength: 4)

                    Button("Cancel") {
                        withAnimation(.easeOut(duration: 0.15)) {
                            isConfirmingLimitsOff = false
                        }
                    }
                    .buttonStyle(.plain)
                    .font(StillnessFont.labelSm)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                }
                .padding(.top, 2)
            }

            if !topDailySites.isEmpty {
                VStack(spacing: 6) {
                    ForEach(topDailySites) { site in
                        PopoverSiteRow(
                            site: site,
                            masterActive: model.dailyLimits.isActive
                        )
                    }
                }
                .opacity(model.dailyLimits.isActive ? 1 : 0.55)
            }
        }
        .padding(14)
    }

    private var dailyLimitsSubtitle: String {
        if model.dailyLimits.sites.isEmpty {
            return "No websites configured"
        }
        if !model.dailyLimits.isActive {
            return "Limits paused"
        }
        return "\(model.dailyLimits.enabledSites.count) active · \(model.dailyLimits.reachedSitesCount) reached"
    }

    private func sitePriorityRank(_ site: DailyLimitSite) -> Int {
        if site.activeBreak != nil { return 0 }
        if site.isEnabled && site.isReached { return 1 }
        if site.isEnabled { return 2 }
        return 3
    }

    // MARK: - Footer Actions

    private var footerSection: some View {
        VStack(spacing: 2) {
            PopoverFooterButton(
                title: "Open Focusward…",
                icon: "arrow.up.forward.square",
                shortcut: "⌘O",
                emphasize: true,
                action: showMainWindow
            )
            .keyboardShortcut("o", modifiers: .command)

            PopoverFooterButton(
                title: "Quit Focusward",
                icon: "power",
                shortcut: "⌘Q",
                emphasize: false
            ) {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(StillnessColor.popoverHeaderFill)
    }
}

private struct PopoverSiteRow: View {
    let site: DailyLimitSite
    let masterActive: Bool

    private var isEffectivelyActive: Bool { masterActive && site.isEnabled }

    var body: some View {
        HStack {
            Text(site.domain)
                .font(StillnessFont.monoSm)
                .foregroundStyle(StillnessColor.onSurface)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 8)

            if !isEffectivelyActive {
                Text("Paused")
                    .font(StillnessFont.monoSm)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            } else if let activeBreak = site.activeBreak {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(countdownText(seconds: activeBreak.secondsLeft(at: context.date)))
                        .font(StillnessFont.monoSm.weight(.medium))
                        .foregroundStyle(StillnessColor.secondary)
                }
            } else if site.isReached {
                Text("Reached")
                    .font(StillnessFont.monoSm.weight(.medium))
                    .foregroundStyle(StillnessColor.error)
            } else {
                Text("\(site.remainingMinutes)m left")
                    .font(StillnessFont.monoSm)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous)
                .fill(StillnessColor.surfaceContainerLow.opacity(0.8))
        )
    }
}

private struct PopoverFooterButton: View {
    let title: String
    let icon: String
    let shortcut: String
    let emphasize: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isHovered ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant)
                    .frame(width: 16)
                Text(title)
                    .font(StillnessFont.labelMd)
                    .foregroundStyle(emphasize || isHovered ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant)
                Spacer()
                Text(shortcut)
                    .font(StillnessFont.monoSm)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous)
                    .fill(isHovered ? StillnessColor.surfaceContainer : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
