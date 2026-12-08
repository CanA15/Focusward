import SwiftUI

struct StatisticsView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var timeframe: StatisticsTimeframe = .sevenDays
    @State private var timelineOrigin = Date()
    @State private var hoveredBarID: String?

    var body: some View {
        StillnessPage {
            StillnessPageHeader(title: "Statistics") {
                StillnessSegmentedControl(
                    options: StatisticsTimeframe.allCases,
                    selection: timeframe,
                    label: \.rawValue
                ) { timeframe = $0 }
            }

            TimelineView(.periodic(from: timelineOrigin, by: model.isSessionActive ? 1 : 60)) { context in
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
        .onChange(of: timeframe) { _, _ in hoveredBarID = nil }
    }

    private func kpiRow(summary: StatisticsSummary) -> some View {
        HStack(alignment: .top, spacing: 12) {
            MetricGroup(
                title: "Session time",
                value: FocusStatistics.formatFocusDuration(summary.totalFocusSeconds),
                detail: focusDetail(for: summary),
                highlightsDetail: (summary.focusTrendPercent ?? 0) > 0
            )

            MetricGroup(
                title: "Visits blocked",
                value: "\(summary.totalBlockedAttempts)",
                detail: blockedWebsitesDetail(count: summary.distinctBlockedWebsites),
                highlightsDetail: false
            )

            MetricGroup(
                title: "Stayed blocked",
                value: "\(summary.frictionSaves)",
                detail: "Stopped before unlocking",
                highlightsDetail: false
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func blockedWebsitesDetail(count: Int) -> String {
        switch count {
        case 0: "None yet"
        case 1: "1 website"
        default: "Across \(count) websites"
        }
    }

    private func focusDetail(for summary: StatisticsSummary) -> String {
        if let trend = summary.focusTrendPercent {
            let windowLabel = timeframe == .sevenDays ? "last week" : "last month"
            let label = trend > 999 ? ">+999%" : "\(trend > 0 ? "+" : "")\(trend)%"
            return "\(label) vs \(windowLabel)"
        }
        if summary.completedSessions > 0 {
            return summary.hasActiveSession
                ? "\(summary.completedSessions) done · 1 active"
                : countText(summary.completedSessions, singular: "session")
        }
        if summary.hasActiveSession { return "1 in progress" }
        return summary.totalFocusSeconds > 0 ? "Ended early" : "From Block Sessions"
    }

    private func focusChart(summary: StatisticsSummary) -> some View {
        let maxSeconds = max(summary.bars.map(\.seconds).max() ?? 0, 60)
        let peakBar = summary.bars.first(where: \.isPeak)
        let hoveredBar = hoveredBarID.flatMap { id in summary.bars.first { $0.id == id } }
        let isDense = timeframe == .thirtyDays
        let lastIndex = max(0, summary.bars.count - 1)

        return StillnessGroup {
            VStack(alignment: .leading, spacing: 12) {
                chartHeader(summary: summary, peakBar: peakBar, hoveredBar: hoveredBar)

                GeometryReader { proxy in
                    let barAreaHeight = max(40, proxy.size.height - (isDense ? 20 : 40))
                    HStack(alignment: .bottom, spacing: isDense ? 3 : 10) {
                        ForEach(Array(summary.bars.enumerated()), id: \.element.id) { index, bar in
                            chartBar(
                                bar,
                                index: index,
                                lastIndex: lastIndex,
                                maxSeconds: maxSeconds,
                                barAreaHeight: barAreaHeight,
                                isDense: isDense
                            )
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

    private func chartHeader(
        summary: StatisticsSummary,
        peakBar: FocusChartBar?,
        hoveredBar: FocusChartBar?
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text("Block sessions")
                .font(StillnessFont.bodySemibold)
                .foregroundStyle(StillnessColor.ink)
                .lineLimit(1)

            if !summary.dateRangeLabel.isEmpty {
                Text(summary.dateRangeLabel)
                    .font(StillnessFont.caption)
                    .foregroundStyle(StillnessColor.ink2)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if let hoveredBar {
                Text("\(hoveredBar.tooltipLabel) · \(hoveredBar.valueLabel)")
                    .font(StillnessFont.captionMedium)
                    .foregroundStyle(StillnessColor.ink)
                    .lineLimit(1)
            } else if let peakBar, peakBar.seconds > 0 {
                Text("Peak \(peakBar.tooltipLabel) · \(peakBar.valueLabel)")
                    .font(StillnessFont.caption)
                    .foregroundStyle(StillnessColor.ink2)
                    .lineLimit(1)
            }

            if timeframe == .today {
                StillnessSegmentedControl(
                    options: StatisticsClockFormat.allCases,
                    selection: model.statisticsClockFormat,
                    label: \.rawValue,
                    compact: true
                ) { model.setStatisticsClockFormat($0) }
                .help("Switch between 12-hour and 24-hour clock")
            }
        }
        .frame(height: 24)
    }

    private func chartBar(
        _ bar: FocusChartBar,
        index: Int,
        lastIndex: Int,
        maxSeconds: TimeInterval,
        barAreaHeight: CGFloat,
        isDense: Bool
    ) -> some View {
        let hasValue = bar.seconds > 0
        let isHovered = hoveredBarID == bar.id
        let fraction = hasValue ? min(max(bar.seconds / maxSeconds, 0.05), 1.0) : 0
        let barHeight = hasValue ? max(6, barAreaHeight * fraction) : 3
        let axisAlignment: Alignment =
            if isDense && index == 0 {
                .leading
            } else if isDense && index == lastIndex {
                .trailing
            } else {
                .center
            }

        return VStack(spacing: 6) {
            if !isDense {
                Text(hasValue ? bar.valueLabel : " ")
                    .font(bar.isPeak || isHovered ? StillnessFont.microSemibold : StillnessFont.micro)
                    .foregroundStyle(
                        bar.isPeak ? StillnessColor.accent : (isHovered ? StillnessColor.ink : StillnessColor.ink2)
                    )
                    .lineLimit(1)
                    .fixedSize()
                    .opacity(hasValue ? 1 : 0)
            }

            UnevenRoundedRectangle(
                topLeadingRadius: isDense ? 3 : 5,
                bottomLeadingRadius: 2,
                bottomTrailingRadius: 2,
                topTrailingRadius: isDense ? 3 : 5,
                style: .continuous
            )
            .fill(barFill(bar: bar, hasValue: hasValue, isHovered: isHovered))
            .frame(maxWidth: 34)
            .frame(height: barHeight)

            // Labels overlay a fixed-height slot so a wide date never widens a thin 30-day bar.
            Color.clear
                .frame(height: 14)
                .overlay(alignment: axisAlignment) {
                    Text(bar.showsAxisLabel ? bar.axisLabel : " ")
                        .font(StillnessFont.micro)
                        .foregroundStyle(isHovered ? StillnessColor.ink : StillnessColor.ink2)
                        .lineLimit(1)
                        .fixedSize()
                        .opacity(bar.showsAxisLabel ? 1 : 0)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .contentShape(Rectangle())
        .onHover { hovering in
            if hovering {
                hoveredBarID = bar.id
            } else if hoveredBarID == bar.id {
                hoveredBarID = nil
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(bar.tooltipLabel), \(bar.valueLabel)\(bar.isPeak && hasValue ? ", peak" : "")")
        .help("\(bar.tooltipLabel): \(bar.valueLabel)")
    }

    private func barFill(bar: FocusChartBar, hasValue: Bool, isHovered: Bool) -> Color {
        if bar.isPeak && hasValue { return StillnessColor.accent }
        if hasValue { return isHovered ? StillnessColor.ink2 : StillnessColor.fill2 }
        return isHovered ? StillnessColor.fill2 : StillnessColor.fill
    }

    private func mostBlockedSection(summary: StatisticsSummary) -> some View {
        let visits = countText(summary.totalBlockedAttempts, singular: "visit")
        let headerDetail =
            summary.distinctBlockedWebsites > summary.topBlockedWebsites.count
            ? "Top \(summary.topBlockedWebsites.count) of \(summary.distinctBlockedWebsites) · \(visits)"
            : visits

        return VStack(alignment: .leading, spacing: 0) {
            StillnessSectionLabel(
                title: "Most blocked",
                detail: headerDetail
            )

            StillnessGroup {
                VStack(spacing: 0) {
                    if summary.topBlockedWebsites.isEmpty {
                        Text(emptyBlockedMessage)
                            .font(StillnessFont.body)
                            .foregroundStyle(StillnessColor.ink2)
                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                            .padding(.horizontal, 14)
                    } else {
                        ForEach(Array(summary.topBlockedWebsites.enumerated()), id: \.element.id) { index, item in
                            HStack(spacing: 11) {
                                StillnessDomainLabel(domain: item.domain, selectable: false)
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                StillnessProgressBar(progress: item.shareOfTotal)
                                    .frame(width: 150)

                                Text("\(countText(item.attempts, singular: "visit")) · \(item.percentLabel)")
                                    .font(StillnessFont.caption)
                                    .foregroundStyle(StillnessColor.ink2)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .frame(minWidth: 110, alignment: .trailing)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .frame(minHeight: 46)
                            .stillnessRowDivider(index > 0)
                        }
                    }
                }
            }
        }
    }

    private var emptyBlockedMessage: String {
        switch timeframe {
        case .today: "Nothing blocked today."
        case .sevenDays: "Nothing blocked in the last 7 days."
        case .thirtyDays: "Nothing blocked in the last 30 days."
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
