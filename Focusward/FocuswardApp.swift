import SwiftUI

@main
struct FocuswardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = FocuswardModel.shared
    @State private var selectedSection: FocuswardSection? = .blockSession

    var body: some Scene {
        Window("Focusward", id: "main") {
            MainWindowContent(model: model, appDelegate: appDelegate, selectedSection: $selectedSection)
        }
        .defaultSize(width: 1020, height: 740)
        .windowStyle(.hiddenTitleBar)
        .commands {
            SectionCommands(selectedSection: $selectedSection)
        }

        MenuBarExtra {
            MenuBarContentView(showMainWindow: appDelegate.showMainWindow)
                .environment(model)
        } label: {
            Image(model.isProtectionActive ? "MenuBarIconOn" : "MenuBarIconOff")
                .accessibilityLabel(
                    model.isSessionActive
                        ? "Focusward, blocking"
                        : (model.dailyLimits.isActive ? "Focusward, limits on" : "Focusward, not blocking")
                )
        }
        .menuBarExtraStyle(.window)
    }
}

private struct MainWindowContent: View {
    @Environment(\.openWindow) private var openWindow
    let model: FocuswardModel
    let appDelegate: AppDelegate
    @Binding var selectedSection: FocuswardSection?

    var body: some View {
        let content = ContentView(selectedSection: $selectedSection)
            .environment(model)
            .frame(
                minWidth: 860,
                idealWidth: 1020,
                minHeight: 620,
                idealHeight: 740
            )
            .onAppear {
                appDelegate.openMainWindow = {
                    openWindow(id: "main")
                }
            }

        if #available(macOS 15.0, *) {
            content
                .containerBackground(.ultraThinMaterial, for: .window)
        } else {
            content
        }
    }
}
