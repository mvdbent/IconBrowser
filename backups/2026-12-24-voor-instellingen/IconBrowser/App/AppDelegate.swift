import AppKit

/// Owns what lives longer than a window: the icon catalog (loaded once at launch) and the
/// quick search panel with its menu bar icon and global shortcut. The app keeps running when
/// the main window is closed, so the panel stays available.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let catalog = IconCatalog()
    private var quickPanel: QuickPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        quickPanel = QuickPanelController(catalog: catalog)
        Task { await catalog.load() }
    }

    /// Closing the last window doesn't quit: the menu bar icon and ⌥⇧⌘L keep working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
