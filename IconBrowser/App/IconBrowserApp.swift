import SwiftUI

@main
struct IconBrowserApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var sourcePreferences = SourcePreferences.shared

    var body: some Scene {
        WindowGroup {
            // The catalog lives in the app delegate, so the main window and the quick search
            // panel share it and the icons are only downloaded once.
            ContentView(catalog: appDelegate.catalog, router: appDelegate.router)
                .environment(sourcePreferences)
        }
        .defaultSize(width: 1100, height: 720)
        .commands {
            CommandGroup(after: .appInfo) {
                CheckForUpdatesCommand(updater: appDelegate.updater)
            }
            // App menu → Settings… (⌘,), opening the same window as the quick search panel's gear.
            CommandGroup(replacing: .appSettings) {
                Button {
                    appDelegate.showSettings()
                } label: {
                    Text("Settings…", comment: "Button in the quick search panel and app menu item that opens the Settings window.")
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            // Replaces the standard Find submenu (which also uses ⌘F and is meant for documents)
            // with a single "Search Icons" command.
            CommandGroup(replacing: .textEditing) {
                FindIconsCommand()
            }
        }
    }
}

/// App menu → Check for Updates…, disabled while a check or update is already running.
private struct CheckForUpdatesCommand: View {
    let updater: AppUpdater

    var body: some View {
        Button {
            updater.checkForUpdates()
        } label: {
            Text("Check for Updates…", comment: "App menu, menu bar icon menu and Settings button that checks GitHub for a newer version.")
        }
        .disabled(!updater.canCheckForUpdates)
    }
}
