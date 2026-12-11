import SwiftUI

struct StatisticsView: View {
    @Environment(FocuswardModel.self) private var model
    @State private var timeframe: StatisticsTimeframe = .sevenDays
    @State private var timelineOrigin = Date()
    @State private var hoveredBarID: String?
    @State private var hoveredSite: String?
    @State private var showsAllWebsites = false
    @FocusState private var focusedSite: String?

    var body: some View {
        StillnessPage {
            StillnessPageHeader(
                title: "Statistics",
                subtitle: "Time on the websites in your lists."
            ) {
                StillnessSegmentedControl(
                    options: StatisticsTimeframe.allCases,
                    selection: timeframe,
                    label: \.rawValue,
                    accessibilityLabel: "Timeframe"
                ) { timeframe = $0 }
            }

            TimelineView(.periodic(from: timelineOrigin, by: 60)) { context in
                let _ = context.date
                let summary = model.statisticsSummary(for: timeframe)
                let shown = showsAllWebsites ? summary.websites : Array(summary.websites.prefix(Self.collapsedLimit))
                // Pointing at a website, or focusing its row with the keyboard, shows it in the chart.
                let preview = (hoveredSite ?? focusedSite).flatMap { site in
                    shown.first { $0.domain == site }
                }

                // A new timeframe replaces the numbers and bars at once instead of morphing between layouts.
                VStack(alignment: .leading, spacing: 18) {
                    kpiRow(summary: summary)

                    // The preview stays while the pointer moves from a row into the chart, so one bar can be read.
                    VStack(alignment: .leading, spacing: 18) {
                        WebsiteChart(
                            summary: summary,
                            preview: preview,
                            clockFormat: model.statisticsClockFormat,
                            hoveredBarID: $hoveredBarID,
                            onClockFormat: { model.setStatisticsClockFormat($0) }
                        )
                        websiteTable(summary: summary, shown: shown, preview: preview)
                    }
                    .contentShape(Rectangle())
                    .onHover { hovering in
                        if !hovering {
                            hoveredSite = nil
                            hoveredBarID = nil
                        }
                    }
                }
                .transaction(value: timeframe) { $0.animation = nil }
                .transaction(value: model.statisticsClockFormat) { $0.animation = nil }
            }
        }
        .onChange(of: timeframe) { _, _ in hoveredBarID = nil }
    }

    private func kpiRow(summary: StatisticsSummary) -> some View {
        HStack(alignment: .top, spacing: 12) {
            MetricGroup(
                title: "Time on websites",
                value: FocusStatistics.formatWebsiteDuration(summary.totalSeconds),
                detail: StatisticsCopy.timeDetail(for: summary),
                highlightsDetail: (summary.trendPercent ?? 0) < 0
            )

            MetricGroup(
                title: "Daily average",
                value: FocusStatistics.formatWebsiteDuration(summary.dailyAverageSeconds),
                detail: StatisticsCopy.averageDetail(for: summary.timeframe),
                highlightsDetail: false
            )

            MetricGroup(
                title: "Visits blocked",
                value: "\(summary.totalBlockedAttempts)",
                detail: StatisticsCopy.blockedWebsitesDetail(count: summary.distinctBlockedWebsites),
                highlightsDetail: false
            )
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private static let collapsedLimit = 6

    private func websiteTable(summary: StatisticsSummary, shown: [WebsiteUsage], preview: WebsiteUsage?) -> some View {
        let shownSites = shown.map(\.domain)

        return VStack(alignment: .leading, spacing: 0) {
            StillnessSectionLabel(
                title: "Time by website",
                detail: summary.websites.isEmpty
                    ? nil
                    : "\(countText(summary.websites.count, singular: "website")) · "
                        + FocusStatistics.formatWebsiteDuration(summary.totalSeconds)
            )

            StillnessGroup {
                VStack(spacing: 0) {
                    if shown.isEmpty {
                        Text(StatisticsCopy.emptyTableMessage(for: timeframe, hasListedWebsites: hasListedWebsites))
                            .font(StillnessFont.body)
                            .foregroundStyle(StillnessColor.ink2)
                            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                            .padding(.horizontal, 14)
                    } else {
                        ForEach(Array(shown.enumerated()), id: \.element.id) { index, website in
                            WebsiteRow(
                                website: website,
                                isPreviewed: preview?.domain == website.domain,
                                isOtherPreviewed: preview != nil && preview?.domain != website.domain,
                                showsDivider: index > 0
                            )
                            .focusable(interactions: .activate)
                            .focused($focusedSite, equals: website.domain)
                            .onHover { hovering in
                                if hovering, hoveredSite != website.domain {
                                    hoveredSite = website.domain
                                    hoveredBarID = nil
                                }
                            }
                        }

                        if summary.websites.count > Self.collapsedLimit {
                            ShowAllRow(
                                isExpanded: showsAllWebsites,
                                count: summary.websites.count,
                                onHoverChanged: { hovering in
                                    if hovering { hoveredSite = nil }
                                }
                            ) {
                                showsAllWebsites.toggle()
                                hoveredSite = nil
                            }
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: StillnessRadius.group, style: .continuous))
            }
            // Arrow keys move between websites like a native list; the focused one shows in the chart.
            .onKeyPress(keys: [.upArrow, .downArrow]) { press in
                moveSiteFocus(by: press.key == .downArrow ? 1 : -1, in: shownSites)
            }
            .onKeyPress(.escape) {
                guard focusedSite != nil || hoveredSite != nil else { return .ignored }
                focusedSite = nil
                hoveredSite = nil
                return .handled
            }
        }
    }

    private func moveSiteFocus(by step: Int, in shownSites: [String]) -> KeyPress.Result {
        guard !shownSites.isEmpty else { return .ignored }
        if let current = focusedSite, let index = shownSites.firstIndex(of: current) {
            focusedSite = shownSites[min(max(index + step, 0), shownSites.count - 1)]
        } else {
            focusedSite = step > 0 ? shownSites.first : shownSites.last
        }
        hoveredSite = nil
        hoveredBarID = nil
        return .handled
    }

    private var hasListedWebsites: Bool { !model.trackedWebsites.isEmpty }
}

/// Words for the Statistics screen, kept apart from the view so they can be tested.
enum StatisticsCopy {
    static func timeDetail(for summary: StatisticsSummary) -> String {
        let top = summary.websites.first { $0.seconds > 0 }?.domain
        if summary.timeframe == .today {
            return top.map { "So far · most on \($0)" } ?? "Nothing yet today"
        }
        if let trend = summary.trendPercent {
            let window = summary.timeframe == .sevenDays ? "last week" : "last month"
            if trend == 0 { return "Same as \(window)" }
            let label = trend > 999 ? "+999%" : (trend > 0 ? "+\(trend)%" : "−\(-trend)%")
            return "\(label) vs \(window)"
        }
        return top.map { "Most on \($0)" } ?? "Nothing yet"
    }

    static func averageDetail(for timeframe: StatisticsTimeframe) -> String {
        switch timeframe {
        case .today: "Last 7 days"
        case .sevenDays: "Over 7 days"
        case .thirtyDays: "Over 30 days"
        }
    }

    static func blockedWebsitesDetail(count: Int) -> String {
        switch count {
        case 0: "None yet"
        case 1: "1 website"
        default: "Across \(count) websites"
        }
    }

    static func emptyTableMessage(for timeframe: StatisticsTimeframe, hasListedWebsites: Bool) -> String {
        guard hasListedWebsites else {
            return "Add websites to Block Session or Daily Limits to see your time on them."
        }
        return switch timeframe {
        case .today: "No time on listed websites today."
        case .sevenDays: "No time on listed websites in the last 7 days."
        case .thirtyDays: "No time on listed websites in the last 30 days."
        }
    }

    /// The minutes a bar shows: one website's while it's previewed, otherwise all of them.
    static func barValue(_ bar: WebsiteChartBar, preview: WebsiteUsage?) -> String {
        FocusStatistics.formatWebsiteDuration(bar.seconds(for: preview?.domain)) + (bar.isPartial ? " so far" : "")
    }

    static func chartHeader(summary: StatisticsSummary, hoveredBar: WebsiteChartBar?, preview: WebsiteUsage?)
        -> String
    {
        let format = FocusStatistics.formatWebsiteDuration
        if let bar = hoveredBar {
            if bar.isFuture && bar.totalSeconds <= 0 { return "\(bar.tooltipLabel) · not yet" }
            guard let preview, bar.totalSeconds > 0 else {
                return "\(bar.tooltipLabel) · \(barValue(bar, preview: nil))"
            }
            return "\(bar.tooltipLabel) · \(format(bar.seconds(for: preview.domain))) of \(barValue(bar, preview: nil))"
        }
        if let preview {
            return "\(format(preview.seconds)) · \(FocusStatistics.formatPercentShare(preview.share)) of your time"
        }
        guard let peak = summary.peakBar else { return "" }
        return "Peak \(peak.tooltipLabel) · \(format(peak.totalSeconds))"
    }

    static func barDescription(_ bar: WebsiteChartBar, preview: WebsiteUsage?, isPeak: Bool) -> String {
        if bar.isFuture && bar.totalSeconds <= 0 { return "\(bar.tooltipLabel), not yet" }
        if let preview, bar.totalSeconds > 0 {
            return "\(bar.tooltipLabel), \(preview.domain) "
                + "\(FocusStatistics.formatWebsiteDuration(bar.seconds(for: preview.domain))) of "
                + barValue(bar, preview: nil)
        }
        return "\(bar.tooltipLabel), \(barValue(bar, preview: nil))\(isPeak ? ", peak" : "")"
    }
}

private struct WebsiteChart: View {
    let summary: StatisticsSummary
    let preview: WebsiteUsage?
    let clockFormat: StatisticsClockFormat
    @Binding var hoveredBarID: String?
    let onClockFormat: (StatisticsClockFormat) -> Void

    private var isToday: Bool { summary.timeframe == .today }
    private var isDense: Bool { summary.timeframe != .sevenDays }

    var body: some View {
        let hoveredBar = hoveredBarID.flatMap { id in summary.bars.first { $0.id == id } }
        let lastIndex = max(0, summary.bars.count - 1)

        StillnessGroup {
            VStack(alignment: .leading, spacing: 12) {
                header(hoveredBar: hoveredBar)

                GeometryReader { proxy in
                    let barAreaHeight = max(40, proxy.size.height - (isDense ? 20 : 40))
                    HStack(alignment: .bottom, spacing: barSpacing) {
                        ForEach(Array(summary.bars.enumerated()), id: \.element.id) { index, bar in
                            chartBar(
                                bar,
                                axisAlignment: axisAlignment(index: index, lastIndex: lastIndex),
                                maxSeconds: maxSeconds,
                                barAreaHeight: barAreaHeight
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

    private var barSpacing: CGFloat {
        switch summary.timeframe {
        case .today: 4
        case .sevenDays: 10
        case .thirtyDays: 3
        }
    }

    // A previewed website gets its own scale, so a small website's pattern stays readable.
    private var maxSeconds: TimeInterval {
        let values = summary.bars.map { $0.seconds(for: preview?.domain) }
        let floor: TimeInterval = preview == nil ? (isToday ? 600 : 3_600) : (isToday ? 300 : 600)
        return max(values.max() ?? 0, floor)
    }

    private func axisAlignment(index: Int, lastIndex: Int) -> Alignment {
        if isToday { return .leading }
        guard isDense else { return .center }
        if index == 0 { return .leading }
        return index == lastIndex ? .trailing : .center
    }

    private func header(hoveredBar: WebsiteChartBar?) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(preview?.domain ?? (isToday ? "By hour" : "By day"))
                .font(StillnessFont.bodySemibold)
                .foregroundStyle(StillnessColor.ink)
                .lineLimit(1)
                .truncationMode(.middle)

            Text(summary.dateRangeLabel)
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
                .lineLimit(1)
                .layoutPriority(-1)

            Spacer(minLength: 8)

            Text(StatisticsCopy.chartHeader(summary: summary, hoveredBar: hoveredBar, preview: preview))
                .font(hoveredBar == nil ? StillnessFont.caption : StillnessFont.captionMedium)
                .foregroundStyle(hoveredBar == nil ? StillnessColor.ink2 : StillnessColor.ink)
                .lineLimit(1)
                .layoutPriority(1)

            if isToday {
                StillnessSegmentedControl(
                    options: StatisticsClockFormat.allCases,
                    selection: clockFormat,
                    label: \.rawValue,
                    compact: true,
                    accessibilityLabel: "Clock format",
                    onSelect: onClockFormat
                )
                .help("Switch between 12-hour and 24-hour clock")
            }
        }
        .frame(height: 24)
    }

    private func chartBar(
        _ bar: WebsiteChartBar,
        axisAlignment: Alignment,
        maxSeconds: TimeInterval,
        barAreaHeight: CGFloat
    ) -> some View {
        let seconds = bar.seconds(for: preview?.domain)
        let hasValue = seconds > 0
        let isHovered = hoveredBarID == bar.id
        let isPeak = preview == nil && summary.peakBarID == bar.id
        let barHeight = hasValue ? max(4, barAreaHeight * min(seconds / maxSeconds, 1)) : 3
        // Today and the current hour are still counting, so they're drawn lighter.
        let opacity: Double =
            if hoveredBarID != nil && !isHovered {
                0.4
            } else if bar.isPartial && !isHovered {
                0.5
            } else {
                1
            }
        let description = StatisticsCopy.barDescription(bar, preview: preview, isPeak: isPeak && hasValue)

        return VStack(spacing: 6) {
            if !isDense {
                barLabelSlot(
                    text: hasValue ? StatisticsCopy.barValue(bar, preview: preview) : " ",
                    visible: hasValue,
                    font: isPeak || isHovered ? StillnessFont.microSemibold : StillnessFont.micro,
                    color: isPeak || isHovered ? StillnessColor.ink : StillnessColor.ink2
                )
            }

            UnevenRoundedRectangle(
                topLeadingRadius: hasValue ? (isDense ? 3 : 5) : 2,
                bottomLeadingRadius: 2,
                bottomTrailingRadius: 2,
                topTrailingRadius: hasValue ? (isDense ? 3 : 5) : 2,
                style: .continuous
            )
            .fill(hasValue ? StillnessColor.accent : (isHovered ? StillnessColor.fill2 : StillnessColor.fill))
            .opacity(hasValue ? opacity : 1)
            .frame(maxWidth: 34)
            .frame(height: barHeight)

            barLabelSlot(
                text: bar.showsAxisLabel ? bar.axisLabel : " ",
                visible: bar.showsAxisLabel,
                font: StillnessFont.micro,
                color: isHovered ? StillnessColor.ink : StillnessColor.ink2,
                alignment: axisAlignment
            )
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
        .accessibilityLabel(description)
        .help(description)
    }

    // Labels overlay a fixed-height slot so a wide label never widens a column.
    private func barLabelSlot(
        text: String,
        visible: Bool,
        font: Font,
        color: Color,
        alignment: Alignment = .center
    ) -> some View {
        Color.clear
            .frame(height: 14)
            .overlay(alignment: alignment) {
                Text(text)
                    .font(font)
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize()
                    .opacity(visible ? 1 : 0)
            }
    }
}

private struct WebsiteRow: View {
    let website: WebsiteUsage
    let isPreviewed: Bool
    let isOtherPreviewed: Bool
    let showsDivider: Bool

    var body: some View {
        let time = FocusStatistics.formatWebsiteDuration(website.seconds)
        let visits = countText(website.visits, singular: "visit")

        HStack(spacing: 11) {
            StillnessDomainLabel(domain: website.domain, selectable: false)
                .frame(maxWidth: .infinity, alignment: .leading)

            Text(visits)
                .font(StillnessFont.caption)
                .foregroundStyle(StillnessColor.ink2)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 64, alignment: .trailing)

            StillnessProgressBar(
                progress: website.seconds > 0 ? max(website.share, 0.02) : 0,
                fill: isOtherPreviewed ? StillnessColor.ink3 : StillnessColor.accent
            )
            .frame(width: 140)

            Text(time)
                .font(StillnessFont.captionMedium)
                .foregroundStyle(StillnessColor.ink)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 52, alignment: .trailing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 46)
        .background(isPreviewed ? StillnessColor.fill : Color.clear)
        .stillnessRowDivider(showsDivider)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(website.domain), \(time), \(visits)")
        .accessibilityHint("Shows this website in the chart")
    }
}

private struct ShowAllRow: View {
    let isExpanded: Bool
    let count: Int
    let onHoverChanged: (Bool) -> Void
    let toggle: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Text(isExpanded ? "Show fewer" : "Show all \(count) websites")
                    .font(StillnessFont.bodyMedium)
                Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(StillnessColor.ink2)
            .padding(.leading, 53)
            .padding(.trailing, 14)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
            .background(isHovered ? StillnessColor.fill : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .stillnessRowDivider(true)
        .onHover { hovering in
            isHovered = hovering
            onHoverChanged(hovering)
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
