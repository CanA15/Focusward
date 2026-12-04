import SwiftUI

struct StatisticsView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var timeframe: StatisticsTimeframe = .sevenDays
    @State private var timelineOrigin = Date()

    init() {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                pageHeader

                TimelineView(.periodic(from: timelineOrigin, by: model.isProtectionActive ? 1 : 60)) { context in
                    let _ = context.date
                    let summary = model.statisticsSummary(for: timeframe)

                    // A new timeframe replaces the cards at once instead of morphing bars between layouts.
                    VStack(alignment: .leading, spacing: 24) {
                        kpiRow(summary: summary)
                        focusChartCard(summary: summary)
                        mostBlockedCard(summary: summary)
                    }
                    .transaction(value: timeframe) { $0.animation = nil }
                }
            }
            .frame(maxWidth: 880, alignment: .leading)
            .padding(.horizontal, 32)
            .padding(.top, 36)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Header

    private var pageHeader: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Statistics")
                    .font(StillnessFont.headlineLg)
                    .tracking(-0.5)
                    .foregroundStyle(StillnessColor.onSurface)

                Text("Focus time, blocked distractions, and timed-friction saves across your Mac.")
                    .font(StillnessFont.bodyMd)
                    .foregroundStyle(StillnessColor.onSurfaceVariant)
            }

            Spacer(minLength: 12)

            StillnessSegmentedControl(
                options: StatisticsTimeframe.allCases,
                selection: timeframe,
                label: \.rawValue
            ) { selected in
                timeframe = selected
            }
        }
        .frame(minHeight: 68, alignment: .center)
    }

    // MARK: - 3-Column KPI Summary Row

    private func kpiRow(summary: StatisticsSummary) -> some View {
        HStack(alignment: .top, spacing: 16) {
            KPICard(
                title: "Focus Time",
                icon: "clock",
                iconColor: StillnessColor.primary,
                value: FocusStatistics.formatFocusDuration(summary.totalFocusSeconds),
                subtitle: focusSubtitle(for: summary),
                highlightSubtitle: (summary.focusTrendPercent ?? 0) > 0 || (timeframe == .today && summary.completedSessions > 0)
            )

            KPICard(
                title: "Attempts Blocked",
                icon: "nosign",
                iconColor: StillnessColor.secondary,
                value: "\(summary.totalBlockedAttempts)",
                subtitle: summary.distinctBlockedWebsites == 0
                    ? "No blocked attempts yet"
                    : "Across \(countText(summary.distinctBlockedWebsites, singular: "website"))",
                highlightSubtitle: false
            )

            KPICard(
                title: "Friction Saves",
                icon: "checkmark.shield",
                iconColor: StillnessColor.secondary,
                value: "\(summary.frictionSaves)",
                subtitle: "Aborted \(model.unlockFrictionDelay.label) hold unlocks",
                highlightSubtitle: false
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func focusSubtitle(for summary: StatisticsSummary) -> String {
        if let trend = summary.focusTrendPercent {
            let sign = trend > 0 ? "+" : ""
            let windowLabel = timeframe == .sevenDays ? "7 days" : "30 days"
            return "\(sign)\(trend)% vs prior \(windowLabel)"
        }
        return "\(countText(summary.completedSessions, singular: "session")) completed"
    }

    // MARK: - Daily Focus Hours Bar Chart Card

    private func focusChartCard(summary: StatisticsSummary) -> some View {
        let maxHours = max(summary.bars.map(\.hours).max() ?? 0, 0.25)
        let peakBar = summary.bars.first(where: \.isPeak)

        return StillnessCard(cornerRadius: StillnessRadius.md, padding: 20) {
            VStack(alignment: .leading, spacing: 16) {
                // Only the clock format control depends on the timeframe, so the title and chart never shift.
                HStack(alignment: .center, spacing: 12) {
                    HStack(spacing: 8) {
                        Image(systemName: "chart.bar.xaxis")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(StillnessColor.primary)
                        Text("Daily Focus Hours")
                            .font(StillnessFont.titleMd)
                            .foregroundStyle(StillnessColor.onSurface)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 8)

                    if timeframe == .today {
                        StillnessSegmentedControl(
                            options: StatisticsClockFormat.allCases,
                            selection: model.statisticsClockFormat,
                            label: \.rawValue,
                            isMonospaced: true,
                            compact: true
                        ) { format in
                            model.setStatisticsClockFormat(format)
                        }
                        .help("Switch between 12-hour (AM/PM) and 24-hour time")
                    }
                }
                .frame(height: 28, alignment: .center)

                StillnessDivider()

                GeometryReader { proxy in
                    let barAreaHeight = max(40, proxy.size.height - (timeframe == .thirtyDays ? 28 : 46))
                    HStack(alignment: .bottom, spacing: timeframe == .thirtyDays ? 4 : 16) {
                        ForEach(summary.bars) { bar in
                            let fraction = bar.hours > 0 ? min(max(bar.hours / maxHours, 0.08), 1.0) : 0
                            let barHeight = bar.hours > 0 ? max(8, barAreaHeight * fraction) : 4

                            VStack(spacing: 6) {
                                if timeframe != .thirtyDays {
                                    Text(bar.showsValueLabel ? bar.valueLabel : " ")
                                        .font(StillnessFont.monoSm.weight(bar.isPeak ? .semibold : .regular))
                                        .foregroundStyle(bar.isPeak ? StillnessColor.secondary : StillnessColor.onSurfaceVariant)
                                        .lineLimit(1)
                                        .fixedSize(horizontal: true, vertical: false)
                                        .opacity(bar.showsValueLabel ? 1 : 0)
                                }

                                UnevenRoundedRectangle(
                                    topLeadingRadius: timeframe == .thirtyDays ? 3 : 6,
                                    bottomLeadingRadius: 0,
                                    bottomTrailingRadius: 0,
                                    topTrailingRadius: timeframe == .thirtyDays ? 3 : 6,
                                    style: .continuous
                                )
                                .fill(
                                    bar.hours == 0
                                        ? StillnessColor.surfaceContainer
                                        : (bar.isPeak ? StillnessColor.secondary : StillnessColor.primary.opacity(0.85))
                                )
                                .frame(maxWidth: timeframe == .thirtyDays ? 14 : 40)
                                .frame(height: barHeight)

                                Color.clear
                                    .frame(height: 15)
                                    .overlay {
                                        Text(bar.showsAxisLabel ? bar.axisLabel : " ")
                                            .font(StillnessFont.labelSm.monospacedDigit().weight(bar.isPeak ? .semibold : .medium))
                                            .foregroundStyle(bar.isPeak ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                            .opacity(bar.showsAxisLabel ? 1 : 0)
                                    }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .help("\(bar.tooltipLabel): \(bar.valueLabel)")
                        }
                    }
                }
                .frame(height: 184)
                .padding(.top, 4)

                // The legend sits below the chart, left-aligned, so its changing peak label moves nothing else.
                HStack(spacing: 16) {
                    legendItem(color: StillnessColor.primary, label: "Focus session")
                    legendItem(color: StillnessColor.secondary, label: peakLegendLabel(peakBar: peakBar))
                }
                .frame(height: 16, alignment: .leading)
            }
        }
    }

    private func peakLegendLabel(peakBar: FocusChartBar?) -> String {
        switch timeframe {
        case .today:
            "Peak window"
        case .sevenDays:
            "Peak day"
        case .thirtyDays:
            if let peakBar, peakBar.hours > 0 {
                "Peak day (\(peakBar.valueLabel))"
            } else {
                "Peak day"
            }
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 10, height: 10)
            Text(label)
                .font(StillnessFont.bodySm)
                .foregroundStyle(StillnessColor.onSurfaceVariant)
                .lineLimit(1)
        }
    }

    // MARK: - Most Blocked Websites Breakdown Card

    private func mostBlockedCard(summary: StatisticsSummary) -> some View {
        StillnessCard(cornerRadius: StillnessRadius.md, padding: 20) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    HStack(spacing: 8) {
                        Image(systemName: "globe")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(StillnessColor.secondary)
                        Text("Most Blocked Websites")
                            .font(StillnessFont.titleMd)
                            .foregroundStyle(StillnessColor.onSurface)
                    }

                    Spacer()

                    Text("\(summary.totalBlockedAttempts) total attempt\(summary.totalBlockedAttempts == 1 ? "" : "s")")
                        .font(StillnessFont.monoMd)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                }
                .padding(.bottom, 12)

                StillnessDivider()

                if summary.topBlockedWebsites.isEmpty {
                    Text("No websites have been blocked in this timeframe yet. Start a Block Session or turn on Daily Limits to track blocked distractions locally.")
                        .font(StillnessFont.bodyMd)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .padding(.top, 16)
                } else {
                    ForEach(Array(summary.topBlockedWebsites.enumerated()), id: \.element.id) { index, item in
                        HStack(spacing: 16) {
                            HStack(spacing: 12) {
                                DomainIconBadge(domain: item.domain, size: 32)
                                Text(item.domain)
                                    .font(StillnessFont.monoMd)
                                    .foregroundStyle(StillnessColor.onSurface)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .frame(minWidth: 160, maxWidth: 220, alignment: .leading)

                            StillnessProgressBar(
                                progress: item.relativeShare,
                                fill: StillnessColor.primary,
                                height: 8
                            )
                            .frame(maxWidth: .infinity)

                            Text("\(item.attempts) block\(item.attempts == 1 ? "" : "s") · \(FocusStatistics.formatSavedDuration(item.savedSeconds)) saved")
                                .font(StillnessFont.monoMd)
                                .foregroundStyle(StillnessColor.onSurfaceVariant)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .frame(minWidth: 185, alignment: .trailing)
                        }
                        .padding(.vertical, 12)

                        if index < summary.topBlockedWebsites.count - 1 {
                            StillnessDivider()
                        }
                    }
                }
            }
        }
    }
}

private struct KPICard: View {
    let title: String
    let icon: String
    let iconColor: Color
    let value: String
    let subtitle: String
    let highlightSubtitle: Bool

    var body: some View {
        StillnessCard(cornerRadius: StillnessRadius.md, padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    Text(title)
                        .font(StillnessFont.labelMd)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    Spacer(minLength: 4)
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(iconColor)
                        .accessibilityHidden(true)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(value)
                        .font(StillnessFont.monoLg)
                        .tracking(-0.75)
                        .foregroundStyle(StillnessColor.onSurface)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(minHeight: 42, alignment: .leading)

                    Text(subtitle)
                        .font(StillnessFont.bodySm.monospacedDigit())
                        .foregroundStyle(highlightSubtitle ? StillnessColor.secondary : StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
