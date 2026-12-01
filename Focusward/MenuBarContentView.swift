import AppKit
import SwiftUI

struct MenuBarContentView: View {
    @Environment(FocuswardModel.self) private var model
    let showMainWindow: () -> Void

    init(showMainWindow: @escaping () -> Void) {
        self.showMainWindow = showMainWindow
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 22, height: 22)
                    .accessibilityHidden(true)
                Text("Focusward")
                    .fontWeight(.semibold)
                Spacer()
                Circle()
                    .fill(model.isProtectionActive ? Color.green : Color.secondary)
                    .frame(width: 7, height: 7)
                    .accessibilityHidden(true)
                Text(model.isProtectionActive ? "On" : "Off")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 10)

            VStack(spacing: 6) {
                if model.isSessionActive {
                    sessionCard
                }
                if model.dailyLimits.isActive {
                    dailyLimitsCard
                }
                if !model.isProtectionActive {
                    Text("No session or daily limit is active.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(.horizontal, 4)

            Divider()
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 4)

            VStack(spacing: 0) {
                Button("Open Focusward", action: showMainWindow)

                ForEach(model.dailyLimits.sitesOnBreak) { site in
                    Button("End Break for \(site.domain)") {
                        model.endDailyBreak(for: site.domain)
                    }
                }

                Divider()
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)

                Button {
                    NSApp.terminate(nil)
                } label: {
                    HStack {
                        Text("Quit Focusward")
                        Spacer()
                        // The row color changes on hover, so the shortcut uses an opacity of that color.
                        Text("⌘Q")
                            .opacity(0.55)
                    }
                }
            }
            .buttonStyle(MenuRowButtonStyle())
        }
        .padding(6)
        .frame(width: 300)
    }

    private var sessionCard: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Focus Session")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(countdownText(seconds: model.sessionSecondsLeft(at: context.date)))
                    .font(.system(size: 34, weight: .light).monospacedDigit())
                    .tracking(-0.5)
            }
            if let end = model.sessionEnd {
                Text("\(endText(for: end)) · \(countText(model.redirectedTabCount, singular: "tab")) redirected")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Text(model.automationMessage)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var dailyLimitsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Daily Limits")
                    .fontWeight(.semibold)
                Spacer()
                Text(countText(model.dailyLimits.sites.count, singular: "website"))
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)

            if !model.isSessionActive || model.dailyLimitsMessage != model.automationMessage {
                Text(model.dailyLimitsMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            ForEach(model.dailyLimits.sitesOnBreak) { site in
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    HStack(spacing: 8) {
                        Image(systemName: "cup.and.saucer")
                            .foregroundStyle(.tint)
                            .accessibilityHidden(true)
                        Text(site.domain)
                        Spacer()
                        Text(countdownText(seconds: site.activeBreak?.secondsLeft(at: context.date) ?? 0))
                            .fontWeight(.medium)
                            .foregroundStyle(.tint)
                            .monospacedDigit()
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct MenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MenuRow(configuration: configuration)
    }

    private struct MenuRow: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 26)
                .foregroundStyle(isHovered ? Color.white : Color.primary)
                .background(
                    isHovered ? Color.accentColor.opacity(configuration.isPressed ? 0.8 : 1) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}
