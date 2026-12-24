import SwiftUI

@main
struct IconBrowserApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            // The catalog lives in the app delegate, so the main window and the quick search
            // panel share it and the icons are only downloaded once.
            ContentView(catalog: appDelegate.catalog)
        }
    }
}
