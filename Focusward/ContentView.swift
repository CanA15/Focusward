import SwiftUI

struct ContentView: View {
    @Binding var selectedSection: FocuswardSection?

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $selectedSection)
                .navigationSplitViewColumnWidth(min: 196, ideal: 212, max: 244)
        } detail: {
            Group {
                switch selectedSection ?? .focusSession {
                case .focusSession:
                    FocusSessionView()
                case .dailyLimits:
                    DailyLimitsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GlassCanvasBackground())
            .toolbarBackground(.hidden, for: .windowToolbar)
        }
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
    case focusSession = "Focus Session"
    case dailyLimits = "Daily Limits"

    var id: Self { self }
}

private struct Sidebar: View {
    @Environment(FocuswardModel.self) private var model
    @Binding var selection: FocuswardSection?

    private var activeSection: FocuswardSection {
        selection ?? .focusSession
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                SidebarNavButton(
                    isSelected: activeSection == .focusSession,
                    action: { selection = .focusSession }
                ) {
                    TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                        HStack(spacing: 8) {
                            Image(systemName: "clock")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(activeSection == .focusSession ? FocuswardPalette.ink : FocuswardPalette.muted)
                                .frame(width: 16)
                            StableWeightText(
                                text: FocuswardSection.focusSession.rawValue,
                                size: 13,
                                weight: activeSection == .focusSession ? .medium : .regular,
                                tracking: -0.15
                            )
                            .lineLimit(1)
                            .foregroundStyle(activeSection == .focusSession ? FocuswardPalette.ink : FocuswardPalette.muted)
                            Spacer()
                            if model.isSessionActive {
                                SidebarBadge(text: countdownText(seconds: model.sessionSecondsLeft(at: context.date)))
                            }
                        }
                    }
                }

                SidebarNavButton(
                    isSelected: activeSection == .dailyLimits,
                    action: { selection = .dailyLimits }
                ) {
                    HStack(spacing: 8) {
                        Image(systemName: "shield")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(activeSection == .dailyLimits ? FocuswardPalette.ink : FocuswardPalette.muted)
                            .frame(width: 16)
                        StableWeightText(
                            text: FocuswardSection.dailyLimits.rawValue,
                            size: 13,
                            weight: activeSection == .dailyLimits ? .medium : .regular,
                            tracking: -0.15
                        )
                        .lineLimit(1)
                        .foregroundStyle(activeSection == .dailyLimits ? FocuswardPalette.ink : FocuswardPalette.muted)
                        Spacer()
                        if model.dailyLimits.isActive {
                            SidebarBadge(text: "On")
                        }
                    }
                }
            }
            .padding(.top, 12)

            Spacer()

            ProtectionStatus()
        }
        .padding(.horizontal, 12)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(GlassCanvasBackground(tint: FocuswardPalette.sidebarCanvas))
        .overlay {
            if #available(macOS 26.0, *) {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(FocuswardPalette.sidebarBorderGradient, lineWidth: 1)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
            } else {
                HStack(spacing: 0) {
                    Spacer()
                    Rectangle()
                        .fill(FocuswardPalette.sidebarBorderGradient)
                        .frame(width: 1)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
    }
}

private struct SidebarNavButton<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            label()
                .frame(minHeight: 20)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(isSelected ? FocuswardPalette.navSelected : (isHovered ? FocuswardPalette.rowHover : .clear))
                )
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct SidebarBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(FocuswardPalette.muted)
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(FocuswardPalette.pillBackground, in: Capsule())
    }
}

private struct ProtectionStatus: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(model.isProtectionActive ? FocuswardPalette.activeDot : FocuswardPalette.faint)
                .frame(width: 6.5, height: 6.5)
                .shadow(color: model.isProtectionActive ? FocuswardPalette.activeDotGlow : .clear, radius: 3)
                .accessibilityHidden(true)
            Text(model.isProtectionActive ? "Protection On" : "Protection Off")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(model.isProtectionActive ? FocuswardPalette.ink : FocuswardPalette.muted)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(FocuswardPalette.card)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(FocuswardPalette.cardBorderGradient, lineWidth: 1)
                }
        }
        .accessibilityElement(children: .combine)
    }
}
