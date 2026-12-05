import SwiftUI

struct ContentView: View {
    @Binding var selectedSection: FocuswardSection?

    private var activeSection: FocuswardSection {
        selectedSection ?? .blockSession
    }

    var body: some View {
        HStack(spacing: 0) {
            StillnessSidebar(selection: $selectedSection)
                .frame(width: 212)

            Rectangle()
                .fill(StillnessColor.line)
                .frame(width: 1)
                .ignoresSafeArea()

            ZStack {
                StillnessColor.canvas
                    .ignoresSafeArea()

                Group {
                    switch activeSection {
                    case .blockSession:
                        FocusSessionView()
                    case .dailyLimits:
                        DailyLimitsView()
                    case .statistics:
                        StatisticsView()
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
            HStack(spacing: 9) {
                StillnessBrandBadge(size: 26)
                Text("Focusward")
                    .font(.system(size: 14, weight: .semibold))
                    .tracking(-0.14)
                    .foregroundStyle(StillnessColor.ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 16)

            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(FocuswardSection.allCases.enumerated()), id: \.element) { index, section in
                    // Switching sections is frequent and keyboard-driven, so it changes instantly.
                    SidebarNavItem(
                        section: section,
                        shortcut: "⌘\(index + 1)",
                        isSelected: activeSection == section
                    ) {
                        selection = section
                    }
                }
            }

            Spacer(minLength: 16)

            SidebarStatus()
        }
        .padding(.top, 50)
        .padding(.horizontal, 10)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(StillnessSidebarBackdrop())
    }
}

private struct SidebarNavItem: View {
    let section: FocuswardSection
    let shortcut: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: section.symbolName)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isSelected ? StillnessColor.onAccent : StillnessColor.accent)
                    .frame(width: 18)
                Text(section.rawValue)
                    .font(StillnessFont.bodyMedium)
                    .foregroundStyle(isSelected ? StillnessColor.onAccent : StillnessColor.ink)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(shortcut)
                    .font(StillnessFont.caption)
                    .foregroundStyle(isSelected ? StillnessColor.onAccent.opacity(0.7) : StillnessColor.ink3)
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background {
                let shape = RoundedRectangle(cornerRadius: StillnessRadius.control, style: .continuous)
                if isSelected {
                    shape.fill(StillnessColor.accent)
                } else if isHovered {
                    shape.fill(StillnessColor.fill)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: StillnessRadius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SidebarStatus: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Circle()
                    .fill(model.isProtectionActive ? StillnessColor.accent : StillnessColor.ink3)
                    .frame(width: 7, height: 7)
                    .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(StillnessFont.bodySemibold)
                        .foregroundStyle(StillnessColor.ink)
                    if let detail = detail(at: context.date) {
                        Text(detail)
                            .font(StillnessFont.caption)
                            .foregroundStyle(StillnessColor.ink2)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 10)
        .padding(.bottom, 2)
        .overlay(alignment: .top) {
            StillnessDivider()
        }
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        if model.isSessionActive { return "Blocking" }
        if model.dailyLimits.isActive { return "Limits on" }
        return "Not blocking"
    }

    private func detail(at date: Date) -> String? {
        if model.isSessionActive {
            return "\(countdownText(seconds: model.sessionSecondsLeft(at: date))) left"
        }
        if model.dailyLimits.isActive {
            return "\(model.dailyLimits.reachedSitesCount) used up today"
        }
        return nil
    }
}
