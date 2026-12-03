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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                HStack(spacing: 7) {
                    BrandMarkImage(size: 16)
                    Text("Focusward")
                        .font(.system(size: 13, weight: .semibold))
                        .tracking(-0.2)
                        .foregroundStyle(FocuswardPalette.ink)
                }
                Spacer()
                StatusPill(
                    text: model.isProtectionActive ? "On" : "Off",
                    isActive: model.isProtectionActive
                )
            }

            if model.isProtectionActive {
                activeSections
            } else {
                idleSections
            }

            VStack(alignment: .leading, spacing: 2) {
                HairlineRule()
                    .padding(.bottom, 6)
                MenuActionRow(title: "Open Focusward", action: showMainWindow)
                MenuActionRow(title: "Quit Focusward", shortcut: "⌘Q") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .frame(width: 296)
        .background(GlassCanvasBackground())
    }

    @ViewBuilder
    private var idleSections: some View {
        SurfaceCard(cornerRadius: 12, horizontalPadding: 12, verticalPadding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 3) {
                    ForEach(Self.quickPresets, id: \.self) { minutes in
                        let isSelected = model.durationOption == .preset(minutes)
                        Button {
                            withAnimation(.snappy(duration: 0.2)) {
                                model.selectDuration(.preset(minutes))
                            }
                        } label: {
                            StableWeightText(
                                text: FocusDuration.compactLabel(totalMinutes: minutes),
                                size: 11.5,
                                weight: isSelected ? .medium : .regular,
                                monospacedDigit: true,
                                alignment: .center
                            )
                            .lineLimit(1)
                            .foregroundStyle(isSelected ? FocuswardPalette.ink : FocuswardPalette.muted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                                .background {
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(FocuswardPalette.segmentSelected)
                                            .shadow(color: FocuswardPalette.segmentShadow, radius: 2, y: 1)
                                    }
                                }
                                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(FocuswardPalette.segmentTrack)
                )

                Button {
                    model.startSession()
                } label: {
                    HStack {
                        Text(
                            model.canStartSession
                                ? "Start \(FocusDuration.compactLabel(totalMinutes: model.selectedDurationMinutes)) session"
                                : "Add websites to start"
                        )
                        if model.canStartSession {
                            Spacer()
                            Text("→")
                        }
                    }
                    .font(.system(size: 12.5, weight: model.canStartSession ? .medium : .regular).monospacedDigit())
                    .lineLimit(1)
                    .foregroundStyle(model.canStartSession ? FocuswardPalette.buttonForeground : FocuswardPalette.muted)
                    .frame(maxWidth: .infinity, alignment: model.canStartSession ? .leading : .center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8.5)
                    .background(
                        Capsule()
                            .fill(model.canStartSession ? FocuswardPalette.buttonBackground : FocuswardPalette.pillBackground)
                    )
                    .shadow(color: model.canStartSession ? FocuswardPalette.buttonShadow : .clear, radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .disabled(!model.canStartSession)
            }
        }

        SurfaceCard(cornerRadius: 12, horizontalPadding: 12, verticalPadding: 10) {
            HStack {
                Text("Daily Limits")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(FocuswardPalette.ink)
                Spacer()
                if model.canActivateDailyLimits {
                    Button {
                        model.setDailyLimitsActive(true)
                    } label: {
                        Text("Turn on →")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(FocuswardPalette.ink)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 3.5)
                            .background(FocuswardPalette.pillBackground, in: Capsule())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text("No websites")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FocuswardPalette.faint)
                }
            }
            .frame(minHeight: 22)
        }
    }

    @ViewBuilder
    private var activeSections: some View {
        if model.isSessionActive {
            SurfaceCard(cornerRadius: 12, horizontalPadding: 13, verticalPadding: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Focus Session")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        if let end = model.sessionEnd {
                            Text(endText(for: end))
                                .font(.system(size: 11.5).monospacedDigit())
                        }
                    }
                    .foregroundStyle(FocuswardPalette.muted)

                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        VStack(alignment: .leading, spacing: 10) {
                            ZStack(alignment: .leading) {
                                Text("00:00")
                                    .font(.system(size: 34, weight: .light).monospacedDigit())
                                    .tracking(-1.2)
                                    .hidden()
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)

                                Text(countdownText(seconds: model.sessionSecondsLeft(at: context.date)))
                                    .font(.system(size: 34, weight: .light).monospacedDigit())
                                    .tracking(-1.2)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .foregroundStyle(FocuswardPalette.ink)
                            }
                            .padding(.top, 5)

                            HairlineProgressBar(progress: model.sessionProgress(at: context.date) ?? 0)
                        }
                    }
                }
            }
        }

        if model.dailyLimits.isActive {
            SurfaceCard(cornerRadius: 12, horizontalPadding: 13, verticalPadding: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Daily Limits")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Text(countText(model.dailyLimits.sites.count, singular: "website"))
                            .font(.system(size: 11.5).monospacedDigit())
                    }
                    .foregroundStyle(FocuswardPalette.muted)

                    ForEach(model.dailyLimits.sitesOnBreak) { site in
                        TimelineView(.periodic(from: .now, by: 1)) { context in
                            HStack(alignment: .center, spacing: 8) {
                                Text(site.domain)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(FocuswardPalette.ink)
                                    .lineLimit(1)
                                Spacer()
                                Text(countdownText(seconds: site.activeBreak?.secondsLeft(at: context.date) ?? 0))
                                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                                    .foregroundStyle(FocuswardPalette.activeDot)
                                Button {
                                    model.endDailyBreak(for: site.domain)
                                } label: {
                                    Text("End")
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(FocuswardPalette.ink)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(FocuswardPalette.pillBackground, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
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
                        .font(.system(size: 11.5))
                        .foregroundStyle(FocuswardPalette.faint)
                }
            }
            .font(.system(size: 12.5))
            .foregroundStyle(isHovered ? FocuswardPalette.ink : FocuswardPalette.muted)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isHovered ? FocuswardPalette.rowHover : .clear)
            )
            .padding(.horizontal, -8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}
