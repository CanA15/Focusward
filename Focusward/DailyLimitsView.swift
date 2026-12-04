import SwiftUI

private enum DailyLimitsFilter: String, CaseIterable, Hashable {
    case all = "All"
    case active = "Active"
    case reached = "Reached"
}

struct DailyLimitsView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var searchText = ""
    @State private var filter: DailyLimitsFilter = .all
    @State private var confirmation: DailyConfirmation?

    init() {}

    private var activeBinding: Binding<Bool> {
        Binding(
            get: { model.dailyLimits.isActive },
            set: { active in
                if active {
                    withAnimation(.easeOut(duration: 0.15)) {
                        model.setDailyLimitsActive(true)
                    }
                } else {
                    confirmation = .turnOff
                }
            }
        )
    }

    private var canQuickAdd: Bool {
        !model.dailyLimits.isActive && DomainMatcher.normalizeRule(searchText) != nil
    }

    private var filteredSites: [DailyLimitSite] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let masterOn = model.dailyLimits.isActive
        return model.dailyLimits.sites.filter { site in
            let matchesQuery = query.isEmpty || site.domain.contains(query)
            let isEffectiveActive = masterOn && site.isEnabled
            let isReached = isEffectiveActive && site.isReached
            let matchesFilter: Bool = switch filter {
            case .all: true
            case .active: isEffectiveActive
            case .reached: isReached
            }
            return matchesQuery && matchesFilter
        }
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                pageHeader
                summaryCard
                limitsListSection

                Text(noticeMessage ?? footerCaption)
                    .font(StillnessFont.bodySm)
                    .foregroundStyle(noticeMessage != nil ? StillnessColor.error : StillnessColor.onSurfaceVariant)
                    .padding(.horizontal, 4)
            }
            .frame(maxWidth: 880, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 36)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .sheet(item: $confirmation) { confirmation in
            switch confirmation {
            case .startBreak(let domain):
                BreakRequestSheet(domain: domain)
            case .turnOff:
                TurnOffDailyLimitsSheet(
                    holdDuration: model.unlockFrictionDelay.seconds,
                    onAbort: { model.recordFrictionSave() },
                    onConfirm: {
                        withAnimation(.easeOut(duration: 0.15)) {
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

    // MARK: - Header

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Daily Limits")
                    .font(StillnessFont.headlineLg)
                    .tracking(-0.5)
                    .foregroundStyle(StillnessColor.onSurface)

                Text("Set daily break allowances per website. Listed websites stay blocked until you take a timed break.")
                    .font(StillnessFont.bodyMd)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }

            Spacer(minLength: 12)

            HStack(spacing: 10) {
                StillnessStatusPill(
                    text: "Resets at \(shortTimeText(for: Calendar.current.startOfDay(for: Date())))",
                    icon: "arrow.counterclockwise",
                    style: .secondary
                )

                // Master toggle pill with fixed-width status label to prevent horizontal layout shift
                HStack(spacing: 8) {
                    Text(model.dailyLimits.isActive ? "Limits On" : "Limits Off")
                        .font(StillnessFont.labelMd)
                        .foregroundStyle(model.dailyLimits.isActive ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                        .frame(width: 72, alignment: .leading)

                    Toggle("Enable daily limits", isOn: activeBinding)
                        .labelsHidden()
                        .toggleStyle(StillnessToggleStyle())
                        .disabled(!model.canActivateDailyLimits && !model.dailyLimits.isActive)
                }
                .padding(.leading, 14)
                .padding(.trailing, 6)
                .padding(.vertical, 5)
                .background {
                    let shape = Capsule()
                    ZStack {
                        shape.fill(.ultraThinMaterial)
                        shape.fill(StillnessColor.cardFill)
                    }
                    .overlay {
                        shape.strokeBorder(StillnessColor.cardSpecularBorder, lineWidth: 1)
                    }
                    .overlay {
                        shape.strokeBorder(StillnessColor.cardOutlineRing, lineWidth: 0.75)
                    }
                    .shadow(color: StillnessColor.cardShadow, radius: 6, y: 2)
                }
            }
        }
        .frame(minHeight: 68, alignment: .center)
    }

    // MARK: - Summary Card

    private var summaryCard: some View {
        StillnessCard(cornerRadius: StillnessRadius.md, padding: 24) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Today's Limited Site Usage")
                        .font(StillnessFont.labelMd)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)

                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(formatMinutes(model.dailyLimits.totalUsedMinutes))
                            .font(StillnessFont.monoLg)
                            .tracking(-0.75)
                            .foregroundStyle(StillnessColor.onSurface)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Text("of \(formatMinutes(model.dailyLimits.totalAllowanceMinutes)) total allowance")
                            .font(StillnessFont.bodyMd.monospacedDigit())
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 6) {
                    if model.dailyLimits.isActive && model.dailyLimits.reachedSitesCount > 0 {
                        StillnessStatusPill(
                            text: "\(countText(model.dailyLimits.reachedSitesCount, singular: "site")) at daily limit",
                            icon: "nosign",
                            style: .error
                        )
                    } else if model.dailyLimits.isActive {
                        StillnessStatusPill(
                            text: "\(countText(model.dailyLimits.enabledSites.count, singular: "site")) active",
                            icon: "checkmark.shield.fill",
                            style: .secondary
                        )
                    } else {
                        StillnessStatusPill(
                            text: "Daily limits paused",
                            icon: "pause.circle",
                            style: .neutral
                        )
                    }

                    Text(
                        model.dailyLimits.isActive
                            ? "5s hold to take a break · \(model.unlockFrictionDelay.label) hold to turn off"
                            : "Turn Limits On to enforce break allowances"
                    )
                    .font(StillnessFont.bodySm.monospacedDigit())
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                }
                .frame(minHeight: 54, alignment: .trailing)
            }
        }
    }

    // MARK: - Search, Filter & Website Allowances List

    private var limitsListSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                StillnessSearchAddBar(
                    text: $searchText,
                    placeholder: model.dailyLimits.isActive
                        ? "Filter daily limit websites…"
                        : "Filter websites or add domain (e.g. instagram.com)…",
                    accessibilityLabel: "Filter websites or add domain limit",
                    canSubmit: canQuickAdd
                ) {
                    addSearchedDomain()
                }
                .frame(maxWidth: 420)

                Spacer(minLength: 12)

                StillnessSegmentedControl(
                    options: DailyLimitsFilter.allCases,
                    selection: filter,
                    label: \.rawValue
                ) { selected in
                    filter = selected
                }
            }

            StillnessCard(cornerRadius: StillnessRadius.md, padding: 20) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .center) {
                        HStack(spacing: 8) {
                            Image(systemName: "globe")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(StillnessColor.secondary)
                            Text("Website Allowances")
                                .font(StillnessFont.titleMd)
                                .foregroundStyle(StillnessColor.onSurface)
                        }

                        Spacer()

                        Text(countBadgeText)
                            .font(StillnessFont.monoMd)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                    }
                    .padding(.bottom, 12)

                    StillnessDivider()

                    if model.dailyLimits.sites.isEmpty {
                        Text("No websites configured yet. Enter a domain above (e.g. instagram.com) to add a daily limit.")
                            .font(StillnessFont.bodyMd)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .padding(.top, 16)
                    } else if filteredSites.isEmpty {
                        Text("No websites match the current filter.")
                            .font(StillnessFont.bodyMd)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .padding(.top, 16)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(filteredSites.enumerated()), id: \.element.id) { index, site in
                                DailyLimitRow(site: site) {
                                    confirmation = .startBreak(domain: site.domain)
                                }
                                if index < filteredSites.count - 1 {
                                    StillnessDivider()
                                }
                            }
                        }
                        .opacity(model.dailyLimits.isActive ? 1 : 0.85)
                    }
                }
            }
        }
    }

    private var countBadgeText: String {
        let total = model.dailyLimits.sites.count
        if !model.dailyLimits.isActive {
            return "0 / \(total) active (paused)"
        }
        return "\(model.dailyLimits.enabledSites.count) / \(total) active"
    }

    private var footerCaption: String {
        if model.dailyLimits.isActive {
            return "Turn off Daily Limits to add websites, adjust allowances, or change per-site toggles."
        }
        return "Each rule also applies to its subdomains. Set an allowance to 0m to keep a website blocked all day."
    }

    private func addSearchedDomain() {
        guard !model.dailyLimits.isActive else { return }
        model.dailyDraftDomain = searchText
        let beforeCount = model.dailyLimits.sites.count
        withAnimation(.easeOut(duration: 0.15)) {
            model.addDailyDraftSite()
        }
        if model.dailyLimits.sites.count > beforeCount {
            searchText = ""
        }
    }

    private func formatMinutes(_ totalMinutes: Int) -> String {
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 && mins > 0 {
            return "\(hours)h \(mins)m"
        }
        if hours > 0 {
            return "\(hours)h"
        }
        return "\(mins)m"
    }
}

// MARK: - Daily Limit Row

private struct DailyLimitRow: View {
    @Environment(FocuswardModel.self) private var model
    let site: DailyLimitSite
    let onTakeBreak: () -> Void
    @State private var isHovered = false

    private var isMasterActive: Bool { model.dailyLimits.isActive }
    private var isEffectivelyActive: Bool { isMasterActive && site.isEnabled }
    private var isReached: Bool { isEffectivelyActive && site.isReached }

    private var usedRatio: Double {
        if site.allowanceMinutes == 0 {
            return isEffectivelyActive ? 1.0 : 0.0
        }
        return min(max(site.usedSeconds / site.allowanceSeconds, 0), 1)
    }

    private var barFill: Color {
        if site.activeBreak != nil {
            return StillnessColor.secondary
        }
        if isReached {
            return StillnessColor.error
        }
        return StillnessColor.primary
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
        HStack(alignment: .center, spacing: 12) {
            // Left: Icon + Domain
            HStack(spacing: 10) {
                DomainIconBadge(domain: site.domain, isDimmed: !site.isEnabled, size: 36)
                Text(site.domain)
                    .font(StillnessFont.monoMd)
                    .foregroundStyle(StillnessColor.onSurface)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .textSelection(.enabled)
            }
            .frame(minWidth: 132, maxWidth: 210, alignment: .leading)

            // Middle: Usage readout + progress bar
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(min(site.usedMinutes, site.allowanceMinutes))m / \(site.allowanceMinutes)m")
                        .font(StillnessFont.monoSm)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 4)

                    statusReadout
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                StillnessProgressBar(progress: usedRatio, fill: barFill, height: 8)
            }
            .frame(maxWidth: .infinity)

            // Right: Fixed-width action slots so hovering or toggling Limits On/Off never shifts bars
            HStack(spacing: 10) {
                Button(action: remove) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .frame(width: 26, height: 26)
                        .background(StillnessColor.surfaceContainerLow, in: RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(isMasterActive)
                .opacity(!isMasterActive && isHovered ? 1 : 0)
                .allowsHitTesting(!isMasterActive && isHovered)
                .accessibilityHidden(isMasterActive)
                .accessibilityLabel("Remove \(site.domain)")
                .help("Remove \(site.domain)")

                ZStack {
                    if isMasterActive && site.isEnabled && (site.activeBreak != nil || model.canStartDailyBreak(for: site.domain)) {
                        activeBreakControl
                    } else {
                        allowanceStepper
                    }
                }
                .frame(width: 112)

                Toggle("Enable daily limit for \(site.domain)", isOn: siteToggleBinding)
                    .labelsHidden()
                    .toggleStyle(StillnessToggleStyle())
                    .disabled(isMasterActive)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                .fill(isHovered ? StillnessColor.rowHover : .clear)
        )
        .padding(.horizontal, -8)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if !isMasterActive {
                Button("Remove \(site.domain)", role: .destructive, action: remove)
            }
        }
    }

    @ViewBuilder
    private var statusReadout: some View {
        if !isEffectivelyActive {
            Text("Paused")
                .font(StillnessFont.monoSm)
                .foregroundStyle(StillnessColor.onSurfaceVariant)
        } else if let activeBreak = site.activeBreak {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text("Break · \(countdownText(seconds: activeBreak.secondsLeft(at: context.date)))")
                    .font(StillnessFont.monoSm.weight(.medium))
                    .foregroundStyle(StillnessColor.secondary)
            }
        } else if model.isBlockedBySession(site.domain) {
            Text("In session")
                .font(StillnessFont.monoSm)
                .foregroundStyle(StillnessColor.onSurfaceVariant)
        } else if isReached {
            Text("Reached")
                .font(StillnessFont.monoSm.weight(.medium))
                .foregroundStyle(StillnessColor.error)
        } else {
            Text("\(site.remainingMinutes)m left")
                .font(StillnessFont.monoSm)
                .foregroundStyle(StillnessColor.onSurfaceVariant)
        }
    }

    @ViewBuilder
    private var activeBreakControl: some View {
        if site.activeBreak != nil {
            Button {
                withAnimation(.easeOut(duration: 0.15)) {
                    model.endDailyBreak(for: site.domain)
                }
            } label: {
                Text("End break")
                    .font(StillnessFont.labelSm)
                    .foregroundStyle(StillnessColor.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(StillnessColor.primary, in: RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous))
            }
            .buttonStyle(.plain)
        } else if model.canStartDailyBreak(for: site.domain) {
            Button(action: onTakeBreak) {
                Text("Take break")
                    .font(StillnessFont.labelSm)
                    .foregroundStyle(StillnessColor.onSecondaryContainer)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(StillnessColor.secondaryContainer, in: RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    private var allowanceStepper: some View {
        HStack(spacing: 4) {
            Button {
                model.stepDailyAllowance(for: site.domain, deltaMinutes: -5)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                    .frame(width: 24, height: 24)
                    .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isMasterActive || site.allowanceMinutes <= DailyLimits.allowanceRange.lowerBound)
            .accessibilityLabel("Decrease \(site.domain) limit by 5 minutes")

            Text("\(site.allowanceMinutes)m")
                .font(StillnessFont.monoMd)
                .foregroundStyle(StillnessColor.onSurface)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .multilineTextAlignment(.center)

            Button {
                model.stepDailyAllowance(for: site.domain, deltaMinutes: 5)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                    .frame(width: 24, height: 24)
                    .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(isMasterActive || site.allowanceMinutes >= DailyLimits.allowanceRange.upperBound)
            .accessibilityLabel("Increase \(site.domain) limit by 5 minutes")
        }
        .padding(3)
        .background {
            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                .fill(StillnessColor.surfaceContainerLow)
                .overlay {
                    RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                        .strokeBorder(StillnessColor.outlineVariant.opacity(0.7), lineWidth: 1)
                }
        }
        .opacity(isMasterActive ? 0.55 : 1)
    }

    private func remove() {
        withAnimation(.easeOut(duration: 0.15)) {
            model.removeDailyLimit(for: site.domain)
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
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Turn Off Daily Limits?")
                    .font(StillnessFont.titleMd)
                    .foregroundStyle(StillnessColor.onSurface)
                Text("All listed websites will open with no limit until you turn Daily Limits back on. Any break in progress will end.")
                    .font(StillnessFont.bodyMd)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                    .fixedSize(horizontal: false, vertical: true)
            }

            StillnessDivider()

            VStack(alignment: .leading, spacing: 12) {
                StillnessHoldButton(
                    idleTitle: "Hold \(seconds)s to Turn Off",
                    holdingTitle: { "Holding… \($0)s" },
                    duration: holdDuration,
                    onAbort: onAbort,
                    onComplete: {
                        onConfirm()
                        dismiss()
                    }
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                Text("Hold continuously for \(seconds) seconds. Releasing early resets progress.")
                    .font(StillnessFont.bodySm)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }

            HStack {
                Spacer()
                Button("Keep Limits On", role: .cancel) {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(StillnessFont.labelLg)
                .foregroundStyle(StillnessColor.onSurfaceVariant)
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 400)
        .background(StillnessWindowBackdrop())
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
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(step == .length ? "Take a break on \(domain)" : "Hold to start break")
                    .font(StillnessFont.titleMd)
                    .foregroundStyle(StillnessColor.onSurface)
                Text("\(site?.remainingMinutes ?? 0)m of daily break allowance remaining")
                    .font(StillnessFont.bodySm.monospacedDigit())
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }

            StillnessDivider()

            switch step {
            case .length:
                lengthStep
            case .hold:
                holdStep
            }
        }
        .padding(24)
        .frame(width: 410)
        .background(StillnessWindowBackdrop())
    }

    private var lengthStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Break length")
                    .font(StillnessFont.labelMd)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)

                StillnessSegmentedControl(
                    options: breakLengthOptions,
                    selection: selectedBreakMinutes,
                    label: { minutes in
                        minutes == breakLengthOptions.last ? "All \(minutes)m" : "\(minutes)m"
                    },
                    isMonospaced: true
                ) { chosen in
                    breakMinutes = chosen
                }
            }

            let leftAfter = site?.remainingMinutes(afterBreakOf: selectedBreakMinutes) ?? 0
            Text("After this break, \(leftAfter)m will remain today.")
                .font(StillnessFont.bodySm.monospacedDigit())
                .foregroundStyle(StillnessColor.onSurfaceVariant)

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.plain)
                    .font(StillnessFont.labelLg)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                    .keyboardShortcut(.cancelAction)

                Spacer()

                StillnessPrimaryButton(
                    title: "Continue",
                    isEnabled: selectedBreakMinutes > 0 && !model.isBlockedBySession(domain)
                ) {
                    step = .hold
                }
            }
        }
    }

    private var holdStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let site {
                Text("Opening \(site.domain) for \(selectedBreakMinutes)m (\(site.breakCount) prior break\(site.breakCount == 1 ? "" : "s") today).")
                    .font(StillnessFont.bodyMd.monospacedDigit())
                    .foregroundStyle(StillnessColor.onSurface)
            }

            StillnessHoldButton(
                idleTitle: "Hold 5s to Start Break",
                holdingTitle: { "Holding… \($0)s" },
                duration: 5,
                onAbort: { model.recordFrictionSave() },
                onComplete: startBreak
            )

            Text(failure ?? "Hold continuously for 5 seconds. Releasing early cancels the break.")
                .font(StillnessFont.bodySm)
                .foregroundStyle(failure != nil ? StillnessColor.error : StillnessColor.onSurfaceVariant)

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .buttonStyle(.plain)
                    .font(StillnessFont.labelLg)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private func startBreak() {
        do {
            try withAnimation(.easeOut(duration: 0.15)) {
                try model.startDailyBreak(for: domain, minutes: selectedBreakMinutes)
            }
            dismiss()
        } catch {
            failure = error.localizedDescription
        }
    }
}
