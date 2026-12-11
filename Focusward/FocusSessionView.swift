import AppKit
import SwiftUI

struct FocusSessionView: View {
    @Environment(FocuswardModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var newSiteText = ""
    @State private var overlapNotice: String?
    @State private var isShowingCustomDuration = false
    @State private var completedMinutes: Int?
    @State private var completionToken = 0
    @State private var isShowingSaveNote = false
    @State private var saveNoteToken = 0

    private var stateAnimation: Animation {
        reduceMotion ? StillnessMotion.fade : StillnessMotion.state
    }

    private var swapTransition: AnyTransition {
        StillnessMotion.swapTransition(reduceMotion: reduceMotion)
    }

    var body: some View {
        StillnessPage {
            StillnessPageHeader(
                title: "Block Session",
                subtitle: "Websites stay blocked until the timer ends."
            )

            heroGroup
            websitesSection

            if model.isSessionActive {
                if let monitoringError = model.monitoringError {
                    StillnessCaption(text: monitoringError, isEmphasized: true)
                        .transition(.opacity)
                }
            } else {
                StillnessCaption(
                    text: overlapNotice ?? "Includes subdomains. Nothing leaves this Mac.",
                    isEmphasized: overlapNotice != nil
                )
                .transition(.opacity)
            }
        }
        // Idle and active share one layout: the clock stays put and only the controls around it swap.
        .animation(stateAnimation, value: model.isSessionActive)
        .sheet(isPresented: $isShowingCustomDuration) {
            CustomDurationModal(initialMinutes: model.selectedDurationMinutes) { hours, minutes in
                withAnimation(reduceMotion ? nil : StillnessMotion.easeOut(0.26)) {
                    model.setCustomDuration(hours: hours, minutes: minutes)
                }
            }
        }
        .onChange(of: newSiteText) { _, _ in
            if overlapNotice != nil { overlapNotice = nil }
        }
        .onChange(of: model.sessionEnd) { oldEnd, newEnd in
            showCompletionIfFinished(oldEnd: oldEnd, newEnd: newEnd)
        }
    }

    // MARK: - Hero

    private var heroGroup: some View {
        StillnessGroup {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        clock
                        heroSubtitle
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    heroAction
                }

                heroMiddleRow
                heroFooter
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 16)
        }
    }

    private var clock: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
            let seconds =
                model.isSessionActive
                ? model.sessionSecondsLeft(at: context.date)
                : model.selectedDurationMinutes * 60
            let formatted = countdownText(seconds: seconds)
            Text(formatted)
                .font(StillnessFont.clock)
                .tracking(-1.6)
                .foregroundStyle(StillnessColor.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Rolls only when a change is animated (picking a length); per-second ticks are not.
                .contentTransition(reduceMotion ? .identity : .numericText(value: Double(seconds)))
                .accessibilityLabel(model.isSessionActive ? "Time left" : "Session length")
                .accessibilityValue(formatted)
        }
    }

    private var heroSubtitle: some View {
        Group {
            if model.isSessionActive, let end = model.sessionEnd {
                Text("Until \(untilText(for: end))")
            } else if model.sessionSites.isEmpty {
                Text("Add a website to start")
            } else if model.domains.isEmpty {
                Text("Turn on a website to start")
            } else {
                Text("\(countText(model.domains.count, singular: "website")) will be blocked")
            }
        }
        .font(StillnessFont.body)
        .foregroundStyle(StillnessColor.ink2)
        .lineLimit(1)
        .contentTransition(reduceMotion ? .identity : .numericText())
    }

    @ViewBuilder
    private var heroAction: some View {
        Group {
            if model.isSessionActive {
                StillnessHoldButton(
                    idleTitle: "Hold \(model.unlockFrictionDelay.rawValue)s to end early",
                    duration: model.unlockFrictionDelay.seconds,
                    onAbort: flashSaveNote,
                    onComplete: { model.endSessionEarly() }
                )
                .fixedSize()
                .transition(swapTransition)
            } else if let completedMinutes {
                SessionDoneBadge(minutes: completedMinutes)
                    .transition(swapTransition)
            } else {
                StillnessButton(
                    title: "Start \(shortDurationText(minutes: model.selectedDurationMinutes))",
                    icon: "play.fill",
                    kind: .primary,
                    size: .large,
                    isEnabled: model.canStartSession
                ) {
                    model.startSession()
                }
                .contentTransition(reduceMotion ? .identity : .numericText())
                .keyboardShortcut(.return, modifiers: .command)
                .help("Start blocking (⌘Return)")
                .transition(swapTransition)
            }
        }
        .layoutPriority(1)
    }

    @ViewBuilder
    private var heroMiddleRow: some View {
        if model.isSessionActive {
            TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                let progress = model.sessionProgress(at: context.date) ?? 0
                VStack(alignment: .leading, spacing: 8) {
                    StillnessProgressBar(progress: progress)
                    HStack {
                        Text("\(Int((progress * 100).rounded()))% done")
                        Spacer()
                        let blockedSeconds = model.sessionFocusedSeconds(at: context.date)
                        let elapsed =
                            blockedSeconds == 0
                            ? "0s"
                            : FocusStatistics.formatFocusDuration(TimeInterval(blockedSeconds))
                        Text("\(elapsed) blocked")
                    }
                    .font(StillnessFont.caption)
                    .foregroundStyle(StillnessColor.ink2)
                }
            }
            .transition(swapTransition)
        } else {
            StillnessSegmentedControl(
                options: FocusDuration.presets.map(DurationOption.preset) + [.custom],
                selection: model.durationOption,
                label: durationLabel,
                fillsWidth: true,
                accessibilityLabel: "Session length"
            ) { option in
                switch option {
                case .preset(let minutes): model.selectDuration(.preset(minutes))
                case .custom: isShowingCustomDuration = true
                }
            }
            .transition(swapTransition)
        }
    }

    private var heroFooter: some View {
        HStack(alignment: .center, spacing: 12) {
            if model.isSessionActive {
                HStack(spacing: 5) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 10, weight: .semibold))
                    Text("Block list locked")
                }
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
                .transition(swapTransition)

                Spacer(minLength: 8)

                Text("Released early. Still blocking.")
                    .font(StillnessFont.caption)
                    .foregroundStyle(StillnessColor.ink2)
                    .opacity(isShowingSaveNote ? 1 : 0)
                    .offset(y: isShowingSaveNote || reduceMotion ? 0 : 2)
                    .accessibilityHidden(!isShowingSaveNote)
            } else {
                Text(model.isProtectionActive ? "Ending early · locked while Daily Limits are on" : "Ending early")
                    .font(StillnessFont.body)
                    .foregroundStyle(StillnessColor.ink)
                    .lineLimit(1)
                    .transition(swapTransition)

                Spacer(minLength: 8)

                StillnessSegmentedControl(
                    options: UnlockFrictionDelay.allCases,
                    selection: model.unlockFrictionDelay,
                    label: { "\($0.rawValue)s" },
                    compact: true,
                    isEnabled: !model.isProtectionActive,
                    accessibilityLabel: "Hold delay"
                ) {
                    model.setUnlockFrictionDelay($0)
                }
                .transition(swapTransition)
            }
        }
        .frame(minHeight: 22)
        .padding(.top, 12)
        .overlay(alignment: .top) { StillnessDivider() }
    }

    private func durationLabel(_ option: DurationOption) -> String {
        switch option {
        case .preset(let minutes):
            shortDurationText(minutes: minutes)
        case .custom:
            model.usesCustomDuration ? "\(shortDurationText(minutes: model.customDurationMinutes))…" : "Custom…"
        }
    }

    // MARK: - Websites

    private var websitesSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            StillnessSectionLabel(
                title: "Websites",
                detail: model.isSessionActive
                    ? "\(model.domains.count) blocked"
                    : "\(model.domains.count) of \(model.sessionSites.count) on"
            )

            StillnessGroup {
                VStack(spacing: 0) {
                    ForEach(Array(model.sessionSites.enumerated()), id: \.element.id) { index, site in
                        SessionSiteRow(
                            site: site,
                            isLocked: model.isSessionActive,
                            onToggle: { model.setSessionSiteBlocked(site.domain, isBlocked: $0) },
                            onRemove: {
                                withAnimation(reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.18)) {
                                    model.removeDomain(site.domain)
                                }
                            }
                        )
                        .stillnessRowDivider(index > 0)
                        .transition(StillnessMotion.rowTransition(reduceMotion: reduceMotion))
                    }

                    if !model.isSessionActive {
                        StillnessAddSiteRow(
                            text: $newSiteText,
                            placeholder: "Add a website, like tiktok.com",
                            canSubmit: DomainMatcher.normalizeRule(newSiteText) != nil
                        ) {
                            addSite()
                        }
                        .stillnessRowDivider(!model.sessionSites.isEmpty)
                        .transition(.opacity)
                    }
                }
            }
        }
    }

    private func addSite() {
        if let existing = model.overlappingSessionSite(for: newSiteText),
            let normalized = DomainMatcher.normalizeRule(newSiteText)
        {
            overlapNotice = "\(normalized) overlaps the rule for \(existing.domain)."
            return
        }
        var added = false
        withAnimation(reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.22)) {
            added = model.addSessionSite(newSiteText)
        }
        if added {
            newSiteText = ""
            overlapNotice = nil
        }
    }

    // MARK: - Feedback

    private func flashSaveNote() {
        saveNoteToken += 1
        let token = saveNoteToken
        withAnimation(reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.2)) { isShowingSaveNote = true }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.4))
            guard token == saveNoteToken else { return }
            withAnimation(reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.24)) {
                isShowingSaveNote = false
            }
        }
    }

    /// A session that runs out on its own gets a short "Done" moment; ending early does not.
    private func showCompletionIfFinished(oldEnd: Date?, newEnd: Date?) {
        guard oldEnd != nil, newEnd == nil, let minutes = model.lastCompletedSessionMinutes, minutes > 0 else { return }
        completionToken += 1
        let token = completionToken
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        withAnimation(stateAnimation) { completedMinutes = minutes }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.2))
            guard token == completionToken else { return }
            withAnimation(stateAnimation) { completedMinutes = nil }
        }
    }
}

// MARK: - Subviews

private struct SessionDoneBadge: View {
    let minutes: Int

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn = false

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .stroke(StillnessColor.accent.opacity(0.25), lineWidth: 1.5)
                CheckmarkShape()
                    .trim(from: 0, to: drawn ? 1 : 0)
                    .stroke(
                        StillnessColor.accent, style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
            .frame(width: 34, height: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text("Done")
                    .font(StillnessFont.bodySemibold)
                    .foregroundStyle(StillnessColor.ink)
                Text("\(shortDurationText(minutes: minutes)) blocked")
                    .font(StillnessFont.caption)
                    .foregroundStyle(StillnessColor.ink2)
            }
        }
        .frame(height: 38)
        .accessibilityElement(children: .combine)
        .onAppear {
            if reduceMotion {
                drawn = true
            } else {
                withAnimation(StillnessMotion.easeOut(0.42).delay(0.15)) { drawn = true }
            }
        }
    }
}

private struct CheckmarkShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + rect.width * 0.32, y: rect.minY + rect.height * 0.51))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.63))
        path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.68, y: rect.minY + rect.height * 0.37))
        return path
    }
}

private struct SessionSiteRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let site: SessionSite
    let isLocked: Bool
    let onToggle: (Bool) -> Void
    let onRemove: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 11) {
            StillnessDomainLabel(domain: site.domain, isDimmed: !site.isBlocked, selectable: !isLocked)

            Spacer(minLength: 8)

            if isLocked {
                HStack(spacing: 5) {
                    if site.isBlocked {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    Text(site.isBlocked ? "Blocked" : "Allowed")
                }
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
            } else {
                StillnessHoverRemoveButton(domain: site.domain, isRowHovered: isHovered, action: onRemove)

                Toggle("Block \(site.domain)", isOn: Binding(get: { site.isBlocked }, set: { onToggle($0) }))
                    .stillnessSwitch()
            }
        }
        .animation(reduceMotion ? StillnessMotion.fade : StillnessMotion.easeOut(0.16), value: site.isBlocked)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
        .contextMenu {
            if !isLocked {
                Button("Remove \(site.domain)", role: .destructive, action: onRemove)
            }
        }
    }
}

// MARK: - Custom Session Duration Modal

private struct CustomDurationModal: View {
    private static let quickPicks: [(label: String, minutes: Int)] = [
        ("15m", 15), ("1h", 60), ("3h", 180), ("4h", 240),
    ]

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hours: Int
    @State private var minutes: Int
    let onApply: (Int, Int) -> Void

    init(initialMinutes: Int, onApply: @escaping (Int, Int) -> Void) {
        let comps = FocusDuration.components(totalMinutes: initialMinutes)
        _hours = State(initialValue: min(comps.hours, 12))
        _minutes = State(initialValue: comps.hours >= 12 ? 0 : comps.minutes)
        self.onApply = onApply
    }

    private var totalMinutes: Int { FocusDuration.totalMinutes(hours: hours, minutes: minutes) }
    private var numberAnimation: Animation? { reduceMotion ? nil : StillnessMotion.easeOut(0.26) }

    var body: some View {
        StillnessSheet(title: "Custom length", subtitle: "Up to 12 hours.", width: 380) {
            HStack(spacing: 12) {
                durationStepperColumn(
                    title: "Hours",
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
                    title: "Minutes",
                    value: minutes,
                    canDecrease: minutes > 0,
                    canIncrease: hours < 12 && minutes < 55,
                    onDecrease: { minutes = max(0, minutes - 5) },
                    onIncrease: { minutes = min(55, minutes + 5) }
                )
            }

            HStack(spacing: 6) {
                ForEach(Self.quickPicks, id: \.minutes) { pick in
                    StillnessButton(title: pick.label, size: .small) {
                        withAnimation(numberAnimation) {
                            hours = pick.minutes / 60
                            minutes = pick.minutes % 60
                        }
                    }
                }
            }

            HStack(spacing: 8) {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .controlSize(.large)

                Button("Set length") {
                    guard totalMinutes > 0 else { return }
                    onApply(hours, minutes)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(totalMinutes == 0)
                .keyboardShortcut(.defaultAction)
                .controlSize(.large)
                .tint(StillnessColor.accent)
            }
            .padding(.top, 4)
        }
    }

    private func durationStepperColumn(
        title: String,
        value: Int,
        canDecrease: Bool,
        canIncrease: Bool,
        onDecrease: @escaping () -> Void,
        onIncrease: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(StillnessFont.microSemibold)
                .foregroundStyle(StillnessColor.ink2)

            HStack(spacing: 10) {
                stepperButton(
                    symbol: "minus", label: "Decrease \(title.lowercased())", isEnabled: canDecrease, action: onDecrease
                )
                Text("\(value)")
                    .font(StillnessFont.clockSmall)
                    .foregroundStyle(StillnessColor.ink)
                    .contentTransition(reduceMotion ? .identity : .numericText(value: Double(value)))
                    .frame(minWidth: 44)
                stepperButton(
                    symbol: "plus", label: "Increase \(title.lowercased())", isEnabled: canIncrease, action: onIncrease)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(
            StillnessColor.fill, in: RoundedRectangle(cornerRadius: StillnessRadius.largeButton, style: .continuous))
    }

    private func stepperButton(symbol: String, label: String, isEnabled: Bool, action: @escaping () -> Void)
        -> some View
    {
        Button {
            withAnimation(numberAnimation) { action() }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(StillnessColor.ink)
                .frame(width: 26, height: 26)
                .background(StillnessColor.window, in: Circle())
                .overlay { Circle().strokeBorder(StillnessColor.line, lineWidth: 0.5) }
                .shadow(color: StillnessColor.shadow, radius: 1, y: 1)
                .contentShape(Circle())
        }
        .buttonStyle(StillnessPressStyle(scale: 0.92))
        .disabled(!isEnabled)
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}
