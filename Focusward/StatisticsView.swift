import SwiftUI

struct StatisticsView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var timeframe: StatisticsTimeframe = .sevenDays
    @State private var timelineOrigin = Date()

    init() {}

    var body: some View {
        StillnessPage {
            StillnessPageHeader(title: "Statistics") {
                StillnessSegmentedControl(
                    options: StatisticsTimeframe.allCases,
                    selection: timeframe,
                    label: \.rawValue
                ) { selected in
                    timeframe = selected
                }
            }

            TimelineView(.periodic(from: timelineOrigin, by: model.isProtectionActive ? 1 : 60)) { context in
                let _ = context.date
                let summary = model.statisticsSummary(for: timeframe)

                // A new timeframe replaces the numbers and bars at once instead of morphing between layouts.
                VStack(alignment: .leading, spacing: 18) {
                    kpiRow(summary: summary)
                    focusChart(summary: summary)
                    mostBlockedSection(summary: summary)
                }
                .transaction(value: timeframe) { $0.animation = nil }
            }
        }
    }

    // MARK: - Metrics

    private func kpiRow(summary: StatisticsSummary) -> some View {
        HStack(alignment: .top, spacing: 12) {
            MetricGroup(
                title: "Focus time",
                value: FocusStatistics.formatFocusDuration(summary.totalFocusSeconds),
                detail: focusDetail(for: summary),
                highlightsDetail: (summary.focusTrendPercent ?? 0) > 0
            )

            MetricGroup(
                title: "Visits blocked",
                value: "\(summary.totalBlockedAttempts)",
                detail: summary.distinctBlockedWebsites == 0
                    ? "None yet"
                    : "Across \(countText(summary.distinctBlockedWebsites, singular: "website"))",
                highlightsDetail: false
            )

            MetricGroup(
                title: "Stayed blocked",
                value: "\(summary.frictionSaves)",
                detail: "Started to unblock, then didn't",
                highlightsDetail: false
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func focusDetail(for summary: StatisticsSummary) -> String {
        if let trend = summary.focusTrendPercent {
            let sign = trend > 0 ? "+" : ""
            let windowLabel = timeframe == .sevenDays ? "last week" : "last month"
            return "\(sign)\(trend)% vs \(windowLabel)"
        }
        return countText(summary.completedSessions, singular: "session")
    }

    // MARK: - Chart

    private func focusChart(summary: StatisticsSummary) -> some View {
        let maxHours = max(summary.bars.map(\.hours).max() ?? 0, 0.25)
        let peakBar = summary.bars.first(where: \.isPeak)
        let isDense = timeframe == .thirtyDays

        return StillnessGroup {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    Text("Focus hours")
                        .font(StillnessFont.bodySemibold)
                        .foregroundStyle(StillnessColor.ink)

                    Spacer(minLength: 8)

                    if timeframe == .today {
                        StillnessSegmentedControl(
                            options: StatisticsClockFormat.allCases,
                            selection: model.statisticsClockFormat,
                            label: \.rawValue,
                            compact: true
                        ) { format in
                            model.setStatisticsClockFormat(format)
                        }
                        .help("Switch between 12-hour and 24-hour time")
                    }

                    if let peakBar, peakBar.hours > 0 {
                        Text("Peak \(peakBar.tooltipLabel) · \(peakBar.valueLabel)")
                            .font(StillnessFont.caption)
                            .foregroundStyle(StillnessColor.ink2)
                            .lineLimit(1)
                    }
                }
                .frame(height: 24)

                GeometryReader { proxy in
                    let labelSpace: CGFloat = isDense ? 20 : 40
                    let barAreaHeight = max(40, proxy.size.height - labelSpace)
                    HStack(alignment: .bottom, spacing: isDense ? 3 : 10) {
                        ForEach(summary.bars) { bar in
                            let fraction = bar.hours > 0 ? min(max(bar.hours / maxHours, 0.04), 1.0) : 0
                            let barHeight = bar.hours > 0 ? max(4, barAreaHeight * fraction) : 3

                            VStack(spacing: 6) {
                                if !isDense {
                                    Text(bar.showsValueLabel ? bar.valueLabel : " ")
                                        .font(bar.isPeak ? StillnessFont.microSemibold : StillnessFont.micro)
                                        .foregroundStyle(bar.isPeak ? StillnessColor.accent : StillnessColor.ink2)
                                        .lineLimit(1)
                                        .fixedSize()
                                        .opacity(bar.showsValueLabel ? 1 : 0)
                                }

                                UnevenRoundedRectangle(
                                    topLeadingRadius: isDense ? 3 : 5,
                                    bottomLeadingRadius: 2,
                                    bottomTrailingRadius: 2,
                                    topTrailingRadius: isDense ? 3 : 5,
                                    style: .continuous
                                )
                                .fill(bar.isPeak && bar.hours > 0 ? StillnessColor.accent : StillnessColor.fill2)
                                .frame(maxWidth: 34)
                                .frame(height: barHeight)

                                // Labels overlay a fixed-height slot so a wide date never widens a thin 30-day bar.
                                Color.clear
                                    .frame(height: 14)
                                    .overlay {
                                        Text(bar.showsAxisLabel ? bar.axisLabel : " ")
                                            .font(StillnessFont.micro)
                                            .foregroundStyle(StillnessColor.ink2)
                                            .lineLimit(1)
                                            .fixedSize()
                                            .opacity(bar.showsAxisLabel ? 1 : 0)
                                    }
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            .help("\(bar.tooltipLabel): \(bar.valueLabel)")
                        }
                    }
                }
                .frame(height: 168)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Most Blocked

    private func mostBlockedSection(summary: StatisticsSummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            StillnessSectionLabel(
                title: "Most blocked",
                detail: countText(summary.totalBlockedAttempts, singular: "visit")
            )

            StillnessGroup {
                VStack(spacing: 0) {
                    if summary.topBlockedWebsites.isEmpty {
                        Text("Nothing blocked in this timeframe yet.")
                            .font(StillnessFont.body)
                            .foregroundStyle(StillnessColor.ink2)
                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                            .padding(.horizontal, 14)
                    } else {
                        ForEach(Array(summary.topBlockedWebsites.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 11) {
                                MonogramTile(domain: item.domain)

                                Text(item.domain)
                                    .font(StillnessFont.bodyMedium)
                                    .foregroundStyle(StillnessColor.ink)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                StillnessProgressBar(progress: item.relativeShare)
                                    .frame(width: 150)

                                Text("\(countText(item.attempts, singular: "visit")) · \(FocusStatistics.formatSavedDuration(item.savedSeconds)) saved")
                                    .font(StillnessFont.caption)
                                    .foregroundStyle(StillnessColor.ink2)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .frame(minWidth: 150, alignment: .trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .frame(minHeight: 46)
                            .overlay(alignment: .top) {
                                if index > 0 {
                                    StillnessDivider(leadingInset: 53)
                                        .padding(.trailing, 14)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct MetricGroup: View {
    let title: String
    let value: String
    let detail: String
    let highlightsDetail: Bool

    var body: some View {
        StillnessGroup {
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(StillnessFont.captionMedium)
                    .foregroundStyle(StillnessColor.ink2)
                    .lineLimit(1)

                Text(value)
                    .font(StillnessFont.metric)
                    .tracking(-0.5)
                    .foregroundStyle(StillnessColor.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .padding(.top, 6)
                    .padding(.bottom, 2)

                Text(detail)
                    .font(StillnessFont.caption)
                    .foregroundStyle(highlightsDetail ? StillnessColor.accent : StillnessColor.ink2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}
