import SwiftUI

struct ContentView: View {
    @Binding var selectedSection: FocuswardSection?

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $selectedSection)
                .navigationSplitViewColumnWidth(min: 184, ideal: 196, max: 230)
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
            .background(FocuswardPalette.canvas)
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
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    selection = .focusSession
                } label: {
                    TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                        HStack(alignment: .firstTextBaseline) {
                            Text(FocuswardSection.focusSession.rawValue)
                                .font(.system(size: 13, weight: activeSection == .focusSession ? .medium : .regular))
                                .tracking(-0.2)
                                .foregroundStyle(activeSection == .focusSession ? FocuswardPalette.ink : FocuswardPalette.muted)
                            Spacer()
                            if model.isSessionActive {
                                Text(countdownText(seconds: model.sessionSecondsLeft(at: context.date)))
                                    .font(.system(size: 12).monospacedDigit())
                                    .foregroundStyle(FocuswardPalette.muted)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                }
                .buttonStyle(.plain)

                Button {
                    selection = .dailyLimits
                } label: {
                    HStack(alignment: .firstTextBaseline) {
                        Text(FocuswardSection.dailyLimits.rawValue)
                            .font(.system(size: 13, weight: activeSection == .dailyLimits ? .medium : .regular))
                            .tracking(-0.2)
                            .foregroundStyle(activeSection == .dailyLimits ? FocuswardPalette.ink : FocuswardPalette.muted)
                        Spacer()
                        if model.dailyLimits.isActive {
                            Text("On")
                                .font(.system(size: 12))
                                .foregroundStyle(FocuswardPalette.muted)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 14)

            Spacer()

            ProtectionStatus()
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(FocuswardPalette.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(FocuswardPalette.rule)
                .frame(width: 1)
        }
    }
}

private struct ProtectionStatus: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HairlineRule()
                .padding(.bottom, 10)
            HStack(spacing: 8) {
                Circle()
                    .fill(model.isProtectionActive ? FocuswardPalette.activeDot : FocuswardPalette.faint)
                    .frame(width: 6, height: 6)
                    .accessibilityHidden(true)
                Text(model.isProtectionActive ? "Protection On" : "Protection Off")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(FocuswardPalette.ink)
            }
            Text(model.protectionStatusMessage)
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
                .lineLimit(2)
                .padding(.leading, 14)
        }
        .accessibilityElement(children: .combine)
    }
}
