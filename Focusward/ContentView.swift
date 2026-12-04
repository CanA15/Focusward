import SwiftUI

struct ContentView: View {
    @Binding var selectedSection: FocuswardSection?

    private var activeSection: FocuswardSection {
        selectedSection ?? .blockSession
    }

    var body: some View {
        HStack(spacing: 0) {
            StillnessSidebar(selection: $selectedSection)
                .frame(width: 240)

            Rectangle()
                .fill(StillnessColor.cardSpecularBorder)
                .frame(width: 1)
                .ignoresSafeArea()

            ZStack {
                StillnessWindowBackdrop()

                Group {
                    switch activeSection {
                    case .blockSession:
                        FocusSessionView()
                    case .dailyLimits:
                        DailyLimitsView()
                    case .statistics:
                        StatisticsPlaceholderView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .ignoresSafeArea(.all, edges: .top)
    }
}

struct SectionCommands: Commands {
    @Binding var selectedSection: FocuswardSection?

    var body: some Commands {
        CommandGroup(before: .sidebar) {
            ForEach(Array(FocuswardSection.allCases.enumerated()), id: \.element) { index, section in
                Button(section.rawValue) { selectedSection = section }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
            }
            Divider()
        }
    }
}

enum FocuswardSection: String, CaseIterable, Identifiable {
    case blockSession = "Block Session"
    case dailyLimits = "Daily Limits"
    case statistics = "Statistics"

    var id: Self { self }

    var symbolName: String {
        switch self {
        case .blockSession: "timer"
        case .dailyLimits: "hourglass.tophalf.filled"
        case .statistics: "chart.bar.fill"
        }
    }
}

private struct StillnessSidebar: View {
    @Environment(FocuswardModel.self) private var model
    @Binding var selection: FocuswardSection?

    private var activeSection: FocuswardSection {
        selection ?? .blockSession
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 24) {
                // App Identity
                HStack(spacing: 10) {
                    StillnessBrandBadge(size: 32)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Focusward")
                            .font(StillnessFont.titleMd)
                            .foregroundStyle(StillnessColor.onSurface)
                        Text("Focus Blocker")
                            .font(StillnessFont.bodySm)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)

                // Workspace Navigation
                VStack(alignment: .leading, spacing: 4) {
                    Text("WORKSPACE")
                        .font(.system(size: 11, weight: .semibold))
                        .tracking(0.8)
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .padding(.horizontal, 10)
                        .padding(.bottom, 4)

                    ForEach(FocuswardSection.allCases) { section in
                        SidebarNavItem(
                            section: section,
                            isSelected: activeSection == section
                        ) {
                            withAnimation(.easeOut(duration: 0.1)) {
                                selection = section
                            }
                        }
                    }
                }
            }

            Spacer(minLength: 16)

            // Consistent single-line Protection Status footer card
            ProtectionStatusCard(activeSection: activeSection)
        }
        .padding(.top, 38)
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(StillnessSidebarBackdrop())
    }
}

private struct SidebarNavItem: View {
    let section: FocuswardSection
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: section.symbolName)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                    .frame(width: 18)
                Text(section.rawValue)
                    .font(StillnessFont.labelLg)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? StillnessColor.primary : (isHovered ? StillnessColor.onSurface : StillnessColor.onSurfaceVariant))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background {
                let shape = RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous)
                if isSelected {
                    shape
                        .fill(StillnessColor.navSelectedFill)
                        .overlay {
                            shape.strokeBorder(StillnessColor.outlineVariant.opacity(0.7), lineWidth: 1)
                        }
                        .shadow(color: StillnessColor.cardShadow, radius: 3, y: 1)
                } else if isHovered {
                    shape.fill(StillnessColor.navHoverFill)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.standard, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct ProtectionStatusCard: View {
    @Environment(FocuswardModel.self) private var model
    let activeSection: FocuswardSection

    private var statusWord: String {
        if model.isSessionActive {
            return "Active"
        }
        if model.dailyLimits.isActive {
            return "Tracking"
        }
        return "Ready"
    }

    var body: some View {
        StillnessCard(cornerRadius: StillnessRadius.md, padding: 12) {
            TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text("Protection Status")
                            .font(StillnessFont.labelSm)
                            .foregroundStyle(StillnessColor.onSurfaceVariant)
                            .lineLimit(1)
                            .layoutPriority(1)

                        Spacer(minLength: 4)

                        HStack(spacing: 5) {
                            Circle()
                                .fill(StillnessColor.liveDot)
                                .frame(width: 7, height: 7)
                                .accessibilityHidden(true)
                            Text(statusWord)
                                .font(StillnessFont.labelSm)
                                .foregroundStyle(StillnessColor.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }

                    Text(summaryText(at: context.date))
                        .font(StillnessFont.bodySm.monospacedDigit())
                        .foregroundStyle(StillnessColor.onSurfaceVariant)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func summaryText(at date: Date) -> String {
        if model.isSessionActive {
            let left = countdownText(seconds: model.sessionSecondsLeft(at: date))
            return "\(countText(model.domains.count, singular: "website")) blocked · \(left) left"
        }
        if model.dailyLimits.isActive {
            let active = model.dailyLimits.enabledSites.count
            let reached = model.dailyLimits.reachedSitesCount
            return "\(active) active \(active == 1 ? "limit" : "limits") · \(reached) reached"
        }
        switch activeSection {
        case .dailyLimits:
            return model.dailyLimits.sites.isEmpty ? "No daily limits set" : "All daily limits paused"
        case .statistics:
            return "\(countText(model.domains.count, singular: "website")) tracked"
        case .blockSession:
            return "\(countText(model.domains.count, singular: "website")) selected"
        }
    }
}

private struct StatisticsPlaceholderView: View {
    var body: some View {
        Text("Statistics")
            .font(StillnessFont.headlineLg)
            .foregroundStyle(StillnessColor.onSurface)
    }
}
