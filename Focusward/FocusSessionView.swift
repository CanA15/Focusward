import SwiftUI

private enum SessionWebsiteFilter: String, CaseIterable, Hashable {
    case all = "All"
    case blocked = "Blocked"
    case allowed = "Allowed"
}

struct FocusSessionView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var searchText = ""
    @State private var filter: SessionWebsiteFilter = .all
    @State private var isShowingCustomDuration = false

    init() {}

    private var filteredSites: [SessionSite] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return model.sessionSites.filter { site in
            let matchesQuery = query.isEmpty || site.domain.contains(query)
            let matchesFilter: Bool = switch filter {
            case .all: true
            case .blocked: site.isBlocked
            case .allowed: !site.isBlocked
            }
            return matchesQuery && matchesFilter
        }
    }

    private var canQuickAdd: Bool {
        DomainMatcher.normalizeRule(searchText) != nil
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                pageHeader
                heroCard

                if model.isSessionActive {
                    lockedWebsitesCard
                } else {
                    editableWebsitesSection
                }
            }
            .frame(maxWidth: 880, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 36)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $isShowingCustomDuration) {
            CustomDurationModal(
                initialMinutes: model.selectedDurationMinutes,
                onApply: { hours, minutes in
                    withAnimation(.easeOut(duration: 0.15)) {
                        model.setCustomDuration(hours: hours, minutes: minutes)
                    }
                }
            )
        }
    }

    // MARK: - Header

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Block Session")
                    .font(StillnessFont.headlineLg)
                    .tracking(-0.5)
                    .foregroundStyle(StillnessColor.onSurface)

                Text(
                    model.isSessionActive
                        ? "Focus Shield is active across Safari, Chrome, Arc, and Firefox. Ending early requires timed friction."
                        : "Lock distracting websites for a set duration. Ending early requires timed friction."
                )
                .font(StillnessFont.bodyMd)
                .foregroundStyle(StillnessColor.onSurfaceVariant)
            }

            Spacer(minLength: 12)

            StillnessStatusPill(
                text: model.isSessionActive
                    ? "Shield Active · \(model.unlockFrictionDelay.label) Friction"
                    : "\(model.unlockFrictionDelay.label) Friction",
                icon: model.isSessionActive ? "shield.fill" : "lock.badge.clock",
                style: .secondary
            )
        }
    }

    // MARK: - Hero Card

    private var heroCard: some View {
        StillnessCard(cornerRadius: StillnessRadius.md, padding: 24) {
            if model.isSessionActive {
                activeHeroContent
            } else {
                idleHeroContent
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.isSessionActive)
    }

    private var idleHeroContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    durationChipsRow

                    HStack(alignment: .firstTextBaseline, spacing: 16) {
                        ZStack(alignment: .leading) {
                            Text(model.selectedDurationMinutes >= 60 ? "00:00:00" : "00:00")
                                .font(StillnessFont.monoLg)
                                .tracking(-0.75)
                                .hidden()
                                .accessibilityHidden(true)
                            Text(sessionClockText(seconds: model.selectedDurationMinutes * 60))
                                .font(StillnessFont.monoLg)
                                .tracking(-0.75)
                                .foregroundStyle(StillnessColor.onSurface)
                        }

                        Text("Focus Shield · \(countText(model.domains.count, singular: "website")) queued")
                            .font(StillnessFont.bodyMd.monospacedDigit())
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 8) {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) {
                            model.startSession()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "play.fill")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Start Block Session")
                                .font(StillnessFont.labelLg)
                        }
                        .foregroundStyle(StillnessColor.onPrimary)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                                .fill(StillnessColor.primary)
                        )
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.return, modifiers: .command)
                    .help("Start Block Session (⌘Return)")
                    .disabled(!model.canStartSession)
                    .opacity(model.canStartSession ? 1 : 0.4)

                    Text("Requires \(model.unlockFrictionDelay.label) continuous hold to end early")
                        .font(StillnessFont.bodySm.monospacedDigit())
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            StillnessDivider()

            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: model.isProtectionActive ? "lock.fill" : "slider.horizontal.3")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(model.isProtectionActive ? StillnessColor.secondary : StillnessColor.onSurfaceVariant)
                    Text(
                        model.isProtectionActive
                            ? "Unlock friction delay (locked while Daily Limits are active)"
                            : "Unlock friction delay"
                    )
                        .font(StillnessFont.labelMd)
                        .foregroundStyle(StillnessColor.onSurface)
                }

                Spacer()

                StillnessSegmentedControl(
                    options: UnlockFrictionDelay.allCases,
                    selection: model.unlockFrictionDelay,
                    label: \.label,
                    isMonospaced: true,
                    isEnabled: !model.isProtectionActive
                ) { delay in
                    model.setUnlockFrictionDelay(delay)
                }
            }
        }
    }

    private var durationChipsRow: some View {
        HStack(spacing: 8) {
            ForEach(FocusDuration.presets, id: \.self) { minutes in
                let isSelected = model.durationOption == .preset(minutes)
                DurationChip(
                    title: FocusDuration.presetChipLabel(totalMinutes: minutes),
                    isSelected: isSelected
                ) {
                    withAnimation(.easeOut(duration: 0.1)) {
                        model.selectDuration(.preset(minutes))
                    }
                }
            }

            let isCustom = model.usesCustomDuration
            DurationChip(
                title: isCustom ? customChipTitle : "Custom",
                icon: "pencil",
                isSelected: isCustom
            ) {
                isShowingCustomDuration = true
            }
        }
    }

    private var customChipTitle: String {
        let comps = FocusDuration.components(totalMinutes: model.customDurationMinutes)
        if comps.hours > 0 && comps.minutes > 0 {
            return "\(comps.hours)h \(comps.minutes)m"
        }
        if comps.hours > 0 {
            return "\(comps.hours)h"
        }
        return "\(comps.minutes)m"
    }

    private var activeHeroContent: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center, spacing: 24) {
                // Only the live countdown column ticks every second; the Hold button stays completely static.
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let remaining = model.sessionSecondsLeft(at: context.date)
                    let progress = model.sessionProgress(at: context.date) ?? 0
                    let pct = Int((progress * 100).rounded())
                    let elapsed = activeElapsedSeconds(at: context.date)

                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            StillnessStatusPill(
                                text: "\(activeSessionTotalLabel) session",
                                icon: "lock.fill",
                                style: .secondary
                            )

                            if let end = model.sessionEnd {
                                Text(endText(for: end))
                                    .font(StillnessFont.bodySm.monospacedDigit())
                                    .foregroundStyle(StillnessColor.onSurfaceVariant)
                                    .lineLimit(1)
                            }
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            ZStack(alignment: .leading) {
                                Text(activeClockPlaceholder)
                                    .font(StillnessFont.monoLg)
                                    .tracking(-0.75)
                                    .hidden()
                                    .accessibilityHidden(true)

                                Text(countdownText(seconds: remaining))
                                    .font(StillnessFont.monoLg)
                                    .tracking(-0.75)
                                    .foregroundStyle(StillnessColor.onSurface)
                                    .lineLimit(1)
                            }

                            Text("\(countText(model.domains.count, singular: "website")) blocked")
                                .font(StillnessFont.bodyMd.monospacedDigit())
                                .foregroundStyle(StillnessColor.onSurfaceVariant)
                                .lineLimit(1)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            StillnessProgressBar(progress: progress, fill: StillnessColor.accent, height: 8)
                            HStack {
                                Text("\(pct)% complete")
                                Spacer()
                                Text("\(formatElapsed(seconds: elapsed)) focused")
                            }
                            .font(StillnessFont.bodySm.monospacedDigit())
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .trailing, spacing: 8) {
                    StillnessHoldButton(
                        idleTitle: "Hold \(model.unlockFrictionDelay.label) to Unlock",
                        holdingTitle: { "Holding… \($0)s" },
                        duration: model.unlockFrictionDelay.seconds,
                        onAbort: {
                            model.recordFrictionSave()
                        },
                        onComplete: {
                            withAnimation(.easeOut(duration: 0.2)) {
                                model.endSessionEarly()
                            }
                        }
                    )

                    Text("Requires \(model.unlockFrictionDelay.label) continuous hold to end early")
                        .font(StillnessFont.bodySm.monospacedDigit())
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                }
                .fixedSize(horizontal: true, vertical: false)
            }

            StillnessDivider()

            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(StillnessColor.secondary)
                    Text("Block list locked until session ends")
                        .font(StillnessFont.labelMd)
                        .foregroundStyle(StillnessColor.onSurface)
                }

                Spacer()

                Text("\(model.unlockFrictionDelay.label) hold friction")
                    .font(StillnessFont.monoMd)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }
        }
    }

    private var activeClockPlaceholder: String {
        guard let start = model.sessionStart, let end = model.sessionEnd else { return "00:00" }
        let totalSeconds = Int(max(0, end.timeIntervalSince(start)))
        if totalSeconds >= 86_400 { return "00d 00:00:00" }
        if totalSeconds >= 3_600 { return "00:00:00" }
        return "00:00"
    }

    private var activeSessionTotalLabel: String {
        guard let start = model.sessionStart, let end = model.sessionEnd else {
            return FocusDuration.label(totalMinutes: model.selectedDurationMinutes)
        }
        let minutes = max(1, Int((end.timeIntervalSince(start) / 60).rounded()))
        return FocusDuration.label(totalMinutes: minutes)
    }

    private func activeElapsedSeconds(at date: Date) -> Int {
        guard let start = model.sessionStart else { return 0 }
        let clampedDate = model.sessionEnd.map { min(date, $0) } ?? date
        return max(0, Int(clampedDate.timeIntervalSince(start)))
    }

    private func formatElapsed(seconds: Int) -> String {
        let hours = seconds / 3_600
        let mins = (seconds % 3_600) / 60
        let secs = seconds % 60
        if hours > 0 {
            return String(format: "%dh %02dm", hours, mins)
        }
        return String(format: "%dm %02ds", mins, secs)
    }

    private func sessionClockText(seconds: Int) -> String {
        countdownText(seconds: seconds)
    }

    // MARK: - Editable Websites Section (Idle)

    private var editableWebsitesSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                StillnessSearchAddBar(
                    text: $searchText,
                    placeholder: "Filter websites or add domain (e.g. tiktok.com)…",
                    accessibilityLabel: "Filter websites or add domain",
                    canSubmit: canQuickAdd
                ) {
                    if model.addSessionSite(searchText) {
                        searchText = ""
                    }
                }
                .frame(maxWidth: 420)

                Spacer(minLength: 12)

                StillnessSegmentedControl(
                    options: SessionWebsiteFilter.allCases,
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
                            Text("Websites")
                                .font(StillnessFont.titleMd)
                                .foregroundStyle(StillnessColor.onSurface)
                        }

                        Spacer()

                        Text("\(model.domains.count) / \(model.sessionSites.count) blocked")
                            .font(StillnessFont.monoMd)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                    }
                    .padding(.bottom, 12)

                    StillnessDivider()

                    if model.sessionSites.isEmpty {
                        Text("No websites added yet. Enter a domain above (e.g. youtube.com) to build your block list.")
                            .font(StillnessFont.bodyMd)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .padding(.top, 16)
                    } else if filteredSites.isEmpty {
                        Text("No websites match the current filter.")
                            .font(StillnessFont.bodyMd)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .padding(.top, 16)
                    } else {
                        ForEach(Array(filteredSites.enumerated()), id: \.element.id) { index, site in
                            EditableSessionSiteRow(
                                site: site,
                                onToggle: { isBlocked in
                                    model.setSessionSiteBlocked(site.domain, isBlocked: isBlocked)
                                },
                                onRemove: {
                                    withAnimation(.easeOut(duration: 0.15)) {
                                        model.removeDomain(site.domain)
                                    }
                                }
                            )
                            if index < filteredSites.count - 1 {
                                StillnessDivider()
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Locked Websites Card (Active)

    private var lockedWebsitesCard: some View {
        StillnessCard(cornerRadius: StillnessRadius.md, padding: 20) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    HStack(spacing: 8) {
                        Image(systemName: "globe")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(StillnessColor.secondary)
                        Text("Blocked Websites")
                            .font(StillnessFont.titleMd)
                            .foregroundStyle(StillnessColor.onSurface)
                    }

                    Spacer()

                    Text("\(model.domains.count) blocked · \(model.allowedSessionSitesCount) allowed")
                        .font(StillnessFont.monoMd)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                }
                .padding(.bottom, 12)

                StillnessDivider()

                ForEach(Array(model.sessionSites.enumerated()), id: \.element.id) { index, site in
                    LockedSessionSiteRow(site: site)
                    if index < model.sessionSites.count - 1 {
                        StillnessDivider()
                    }
                }
            }
        }
    }
}

// MARK: - Subviews

private struct DurationChip: View {
    let title: String
    var icon: String? = nil
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(StillnessFont.labelMd.monospacedDigit())
                    .lineLimit(1)
            }
            .foregroundStyle(
                isSelected
                    ? StillnessColor.onPrimary
                    : (isHovered ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant)
            )
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background {
                Capsule()
                    .fill(
                        isSelected
                            ? StillnessColor.primary
                            : (isHovered ? StillnessColor.surfaceContainer : StillnessColor.surfaceContainerLow)
                    )
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                isSelected ? StillnessColor.primary : StillnessColor.outlineVariant,
                                lineWidth: 1
                            )
                    }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct EditableSessionSiteRow: View {
    let site: SessionSite
    let onToggle: (Bool) -> Void
    let onRemove: () -> Void

    @State private var isHovered = false

    private var toggleBinding: Binding<Bool> {
        Binding(
            get: { site.isBlocked },
            set: { onToggle($0) }
        )
    }

    var body: some View {
        HStack(spacing: 12) {
            DomainIconBadge(domain: site.domain, isDimmed: !site.isBlocked, size: 36)

            Text(site.domain)
                .font(StillnessFont.monoMd)
                .foregroundStyle(StillnessColor.onSurface)
                .lineLimit(1)
                .textSelection(.enabled)

            Spacer(minLength: 12)

            if isHovered {
                Button(action: onRemove) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .frame(width: 28, height: 28)
                        .background(StillnessColor.surfaceContainerLow, in: RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(site.domain)")
                .help("Remove \(site.domain)")
            }

            Toggle("Block \(site.domain)", isOn: toggleBinding)
                .labelsHidden()
                .toggleStyle(StillnessToggleStyle())
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                .fill(isHovered ? StillnessColor.rowHover : .clear)
        )
        .padding(.horizontal, -8)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            Button("Remove \(site.domain)", role: .destructive, action: onRemove)
        }
    }
}

private struct LockedSessionSiteRow: View {
    let site: SessionSite

    var body: some View {
        HStack(spacing: 12) {
            DomainIconBadge(domain: site.domain, isDimmed: !site.isBlocked, size: 36)

            Text(site.domain)
                .font(StillnessFont.monoMd)
                .foregroundStyle(site.isBlocked ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant)
                .lineLimit(1)

            Spacer(minLength: 12)

            HStack(spacing: 5) {
                if site.isBlocked {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(StillnessColor.secondary)
                }
                Text(site.isBlocked ? "Blocked" : "Allowed")
                    .font(StillnessFont.labelSm)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background {
                Capsule()
                    .fill(site.isBlocked ? StillnessColor.surfaceContainerLow : StillnessColor.surfaceContainerLowest)
                    .overlay {
                        Capsule()
                            .strokeBorder(StillnessColor.outlineVariant.opacity(0.7), lineWidth: 1)
                    }
            }
        }
        .padding(.vertical, 12)
    }
}

// MARK: - Custom Session Duration Modal

private struct CustomDurationModal: View {
    private static let quickPicks: [(label: String, minutes: Int)] = [
        ("15m", 15),
        ("1h", 60),
        ("3h", 180),
        ("4h", 240),
    ]

    @Environment(\.dismiss) private var dismiss
    @State private var hours: Int
    @State private var minutes: Int
    let onApply: (Int, Int) -> Void

    init(initialMinutes: Int, onApply: @escaping (Int, Int) -> Void) {
        let comps = FocusDuration.components(totalMinutes: initialMinutes)
        _hours = State(initialValue: min(comps.hours, 12))
        _minutes = State(initialValue: comps.minutes)
        self.onApply = onApply
    }

    private var totalMinutes: Int {
        FocusDuration.totalMinutes(hours: hours, minutes: minutes)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Custom Session Duration")
                        .font(StillnessFont.titleMd)
                        .foregroundStyle(StillnessColor.onSurface)
                    Text("Set any focus lock up to 12 hours.")
                        .font(StillnessFont.bodySm)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                }

                Spacer()

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .frame(width: 28, height: 28)
                        .background(StillnessColor.surfaceContainerLow, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close custom duration")
            }

            HStack(spacing: 16) {
                durationStepperColumn(
                    title: "HOURS",
                    value: hours,
                    canDecrease: hours > 0,
                    canIncrease: hours < 12,
                    onDecrease: { hours = max(0, hours - 1) },
                    onIncrease: {
                        hours = min(12, hours + 1)
                        if hours == 12 { minutes = 0 }
                    }
                )

                durationStepperColumn(
                    title: "MINUTES",
                    value: minutes,
                    canDecrease: minutes > 0,
                    canIncrease: hours < 12 && minutes < 55,
                    onDecrease: { minutes = max(0, minutes - 5) },
                    onIncrease: { minutes = min(55, minutes + 5) }
                )
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: StillnessRadius.md, style: .continuous)
                    .fill(StillnessColor.surfaceContainerLow.opacity(0.85))
                    .overlay {
                        RoundedRectangle(cornerRadius: StillnessRadius.md, style: .continuous)
                            .strokeBorder(StillnessColor.outlineVariant.opacity(0.6), lineWidth: 1)
                    }
            }

            HStack(spacing: 8) {
                Text("Quick:")
                    .font(StillnessFont.labelSm)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)

                ForEach(Self.quickPicks, id: \.minutes) { pick in
                    Button {
                        hours = pick.minutes / 60
                        minutes = pick.minutes % 60
                    } label: {
                        Text(pick.label)
                            .font(StillnessFont.monoMd)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background {
                                Capsule()
                                    .fill(StillnessColor.surfaceContainerLow)
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(StillnessColor.outlineVariant.opacity(0.7), lineWidth: 1)
                                    }
                            }
                    }
                    .buttonStyle(.plain)
                }
            }

            StillnessDivider()

            HStack(spacing: 10) {
                Spacer()
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .buttonStyle(.plain)
                .font(StillnessFont.labelLg)
                .foregroundStyle(StillnessColor.onSurface)
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background {
                    RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                        .fill(StillnessColor.surfaceContainerLowest)
                        .overlay {
                            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                                .strokeBorder(StillnessColor.outlineVariant, lineWidth: 1)
                        }
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    guard totalMinutes > 0 else { return }
                    onApply(hours, minutes)
                    dismiss()
                } label: {
                    Text("Set Duration")
                        .font(StillnessFont.labelLg)
                        .foregroundStyle(StillnessColor.onPrimary)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                                .fill(StillnessColor.primary)
                        )
                }
                .buttonStyle(.plain)
                .disabled(totalMinutes == 0)
                .opacity(totalMinutes == 0 ? 0.45 : 1)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 390)
        .background(StillnessWindowBackdrop())
    }

    private func durationStepperColumn(
        title: String,
        value: Int,
        canDecrease: Bool,
        canIncrease: Bool,
        onDecrease: @escaping () -> Void,
        onIncrease: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 8) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(StillnessColor.onSurfaceVariant)

            HStack(spacing: 8) {
                stepperButton(symbol: "minus", isEnabled: canDecrease, action: onDecrease)
                Text("\(value)")
                    .font(StillnessFont.monoHeadline)
                    .foregroundStyle(StillnessColor.onSurface)
                    .frame(width: 52, height: 34)
                    .background {
                        RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                            .fill(StillnessColor.surfaceContainerLowest)
                            .overlay {
                                RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                                    .strokeBorder(StillnessColor.outlineVariant, lineWidth: 1)
                            }
                    }
                stepperButton(symbol: "plus", isEnabled: canIncrease, action: onIncrease)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func stepperButton(symbol: String, isEnabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(StillnessColor.onSurface)
                .frame(width: 28, height: 28)
                .background {
                    RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous)
                        .fill(StillnessColor.surfaceContainerLowest)
                        .overlay {
                            RoundedRectangle(cornerRadius: StillnessRadius.sm, style: .continuous)
                                .strokeBorder(StillnessColor.outlineVariant, lineWidth: 1)
                        }
                }
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.4)
    }
}
