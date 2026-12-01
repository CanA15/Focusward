import AppKit
import SwiftUI

struct MenuBarContentView: View {
    private static let quickPresets = [25, 45, 60, 120]

    @Environment(FocuswardModel.self) private var model
    let showMainWindow: () -> Void

    init(showMainWindow: @escaping () -> Void) {
        self.showMainWindow = showMainWindow
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text("Focusward")
                    .font(.system(size: 13, weight: .medium))
                    .tracking(-0.2)
                    .foregroundStyle(FocuswardPalette.ink)
                Spacer()
                HStack(spacing: 6) {
                    if model.isProtectionActive {
                        Circle()
                            .fill(FocuswardPalette.activeDot)
                            .frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                    Text(model.isProtectionActive ? "On" : "Off")
                        .font(.system(size: 12))
                        .foregroundStyle(model.isProtectionActive ? FocuswardPalette.ink : FocuswardPalette.muted)
                }
            }
            .padding(.bottom, 12)

            HairlineRule()

            if model.isProtectionActive {
                activeSections
            } else {
                idleSections
            }

            VStack(alignment: .leading, spacing: 8) {
                MenuActionRow(title: "Open Focusward", action: showMainWindow)
                MenuActionRow(title: "Quit Focusward", shortcut: "⌘Q") {
                    NSApp.terminate(nil)
                }
            }
            .padding(.top, 12)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(width: 276)
        .background(FocuswardPalette.canvas)
    }

    @ViewBuilder
    private var idleSections: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Focus Session")
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
                .padding(.bottom, 8)

            HStack {
                ForEach(Self.quickPresets, id: \.self) { minutes in
                    let isSelected = model.durationOption == .preset(minutes)
                    Button {
                        model.selectDuration(.preset(minutes))
                    } label: {
                        Text(FocusDuration.compactLabel(totalMinutes: minutes))
                            .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                            .foregroundStyle(isSelected ? FocuswardPalette.ink : FocuswardPalette.muted)
                            .padding(.bottom, 4)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(isSelected ? FocuswardPalette.ink : .clear)
                                    .frame(height: 1.5)
                            }
                    }
                    .buttonStyle(.plain)
                    if minutes != Self.quickPresets.last {
                        Spacer()
                    }
                }
            }
            .padding(.bottom, 12)

            Button {
                model.startSession()
            } label: {
                HStack {
                    Text(
                        model.canStartSession
                            ? "Start \(FocusDuration.compactLabel(totalMinutes: model.selectedDurationMinutes)) session"
                            : "Add websites to start"
                    )
                    Spacer()
                    if model.canStartSession {
                        Text("→")
                    }
                }
                .font(.system(size: 13, weight: model.canStartSession ? .medium : .regular))
                .foregroundStyle(model.canStartSession ? FocuswardPalette.ink : FocuswardPalette.muted)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canStartSession)
        }
        .padding(.vertical, 12)

        HairlineRule()

        HStack {
            Text("Daily Limits")
                .font(.system(size: 13))
                .foregroundStyle(FocuswardPalette.ink)
            Spacer()
            if model.canActivateDailyLimits {
                Button("Turn on →") {
                    model.setDailyLimitsActive(true)
                }
                .buttonStyle(.plain)
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)
            } else {
                Text("No websites")
                    .font(.system(size: 12))
                    .foregroundStyle(FocuswardPalette.faint)
            }
        }
        .padding(.vertical, 12)

        HairlineRule()
    }

    @ViewBuilder
    private var activeSections: some View {
        if model.isSessionActive {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Focus Session")
                    Spacer()
                    if let end = model.sessionEnd {
                        Text(endText(for: end))
                    }
                }
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)

                TimelineView(.periodic(from: .now, by: 1)) { context in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(countdownText(seconds: model.sessionSecondsLeft(at: context.date)))
                            .font(.system(size: 34, weight: .light).monospacedDigit())
                            .tracking(-1.0)
                            .foregroundStyle(FocuswardPalette.ink)
                            .padding(.top, 4)

                        HairlineProgressBar(progress: model.sessionProgress(at: context.date) ?? 0)
                    }
                }
            }
            .padding(.vertical, 12)

            HairlineRule()
        }

        if model.dailyLimits.isActive {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Daily Limits")
                    Spacer()
                    Text(countText(model.dailyLimits.sites.count, singular: "website"))
                }
                .font(.system(size: 12))
                .foregroundStyle(FocuswardPalette.muted)

                ForEach(model.dailyLimits.sitesOnBreak) { site in
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(site.domain)
                                .font(.system(size: 13))
                                .foregroundStyle(FocuswardPalette.ink)
                                .lineLimit(1)
                            Spacer()
                            Text(countdownText(seconds: site.activeBreak?.secondsLeft(at: context.date) ?? 0))
                                .font(.system(size: 12).monospacedDigit())
                                .foregroundStyle(FocuswardPalette.activeDot)
                            Button("End") {
                                model.endDailyBreak(for: site.domain)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 12))
                            .foregroundStyle(FocuswardPalette.muted)
                        }
                    }
                }
            }
            .padding(.vertical, 12)

            HairlineRule()
        }
    }
}

private struct MenuActionRow: View {
    let title: String
    var shortcut: String?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                if let shortcut {
                    Text(shortcut)
                        .font(.system(size: 12))
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(isHovered ? FocuswardPalette.ink : FocuswardPalette.muted)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
