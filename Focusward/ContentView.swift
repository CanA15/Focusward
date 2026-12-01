import SwiftUI

struct ContentView: View {
    @Binding var selectedSection: FocuswardSection?

    var body: some View {
        NavigationSplitView {
            Sidebar(selection: $selectedSection)
                .navigationSplitViewColumnWidth(min: 200, ideal: 212, max: 260)
        } detail: {
            Group {
                switch selectedSection ?? .focusSession {
                case .focusSession:
                    FocusSessionView()
                case .dailyLimits:
                    DailyLimitsView()
                }
            }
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

    var systemImage: String {
        switch self {
        case .focusSession: "timer"
        case .dailyLimits: "cup.and.saucer"
        }
    }
}

private struct Sidebar: View {
    @Environment(FocuswardModel.self) private var model
    @Binding var selection: FocuswardSection?

    var body: some View {
        List(selection: $selection) {
            TimelineView(.animation(minimumInterval: 1, paused: !model.isSessionActive)) { context in
                Label(FocuswardSection.focusSession.rawValue, systemImage: FocuswardSection.focusSession.systemImage)
                    .badge(sessionBadge(at: context.date))
            }
            .tag(FocuswardSection.focusSession)

            Label(FocuswardSection.dailyLimits.rawValue, systemImage: FocuswardSection.dailyLimits.systemImage)
                .badge(model.dailyLimits.isActive ? Text("On") : nil)
                .tag(FocuswardSection.dailyLimits)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            ProtectionStatus()
                .padding(10)
        }
    }

    private func sessionBadge(at date: Date) -> Text? {
        guard model.isSessionActive else { return nil }
        return Text(countdownText(seconds: model.sessionSecondsLeft(at: date)))
            .monospacedDigit()
    }
}

private struct ProtectionStatus: View {
    @Environment(FocuswardModel.self) private var model

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: model.isProtectionActive ? "checkmark.shield.fill" : "shield")
                .font(.title3)
                .foregroundStyle(model.isProtectionActive ? Color.green : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.isProtectionActive ? "Protection On" : "Protection Off")
                    .font(.callout.weight(.semibold))
                Text(model.protectionStatusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .background(.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
