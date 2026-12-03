import SwiftUI

@main
struct FocuswardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = FocuswardModel.shared
    @State private var selectedSection: FocuswardSection? = .focusSession

    var body: some Scene {
        Window("Focusward", id: "main") {
            MainWindowContent(model: model, appDelegate: appDelegate, selectedSection: $selectedSection)
        }
        .defaultSize(width: 880, height: 660)
        .commands {
            SectionCommands(selectedSection: $selectedSection)
        }

        MenuBarExtra {
            MenuBarContentView(showMainWindow: appDelegate.showMainWindow)
                .environment(model)
        } label: {
            Image(model.isProtectionActive ? "MenuBarIconOn" : "MenuBarIconOff")
                .accessibilityLabel(model.isProtectionActive ? "Focusward, protection on" : "Focusward, protection off")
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
                minWidth: 760,
                idealWidth: 880,
                minHeight: 600,
                idealHeight: 660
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
