import SwiftUI

@main
struct IconBrowserApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            // The catalog lives in the app delegate, so the main window and the quick search
            // panel share it and the icons are only downloaded once.
            ContentView(catalog: appDelegate.catalog, router: appDelegate.router)
        }
        .commands {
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
