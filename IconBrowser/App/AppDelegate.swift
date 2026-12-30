import AppKit
import SwiftUI

/// Owns what lives longer than a window: the icon catalog (loaded once at launch), the
/// quick search panel with its menu bar icon and global shortcut, and the Settings window.
/// The app keeps running when the main window is closed, so the panel stays available.
/// Hands a request from the quick search panel ("Open Icon Browser") to the main window:
/// show the panel's search there, or Home when the panel's search field was empty.
@Observable
final class MainWindowRouter {
    struct Request: Equatable {
        let id = UUID()
        let query: String
    }

    /// Set by the panel; the main window applies it and clears it again.
    var pendingRequest: Request?

    func open(query: String) {
        pendingRequest = Request(query: query.trimmingCharacters(in: .whitespaces))
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let catalog = IconCatalog()
    let router = MainWindowRouter()
    /// Sparkle updates; starts checking on launch (see `AppUpdater`).
    let updater = AppUpdater()
    private var quickPanel: QuickPanelController?
    private var settingsWindow: NSWindow?

    /// Applied before launch finishes, so a menu-bar-only setup doesn't flash a Dock icon.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(Self.showDockIcon ? .regular : .accessory)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        quickPanel = QuickPanelController(
            catalog: catalog,
            router: router,
            onOpenSettings: { [weak self] in self?.showSettings() },
            onCheckForUpdates: { [weak self] in self?.updater.checkForUpdates() }
        )
        applyPreferences()
        Task { await catalog.load() }
    }

    /// Closing the last window doesn't quit: the menu bar icon and ⌥⇧⌘L keep working.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    // MARK: - Preferences

    private static var showDockIcon: Bool {
        UserDefaults.standard.object(forKey: PreferenceKey.showDockIcon) as? Bool ?? true
    }

    private static var showMenuBarIcon: Bool {
        UserDefaults.standard.object(forKey: PreferenceKey.showMenuBarIcon) as? Bool ?? true
    }

    /// Shows or hides the Dock icon and the menu bar icon. If both end up off (e.g. edited
    /// defaults), the menu bar icon comes back so the app stays reachable.
    func applyPreferences() {
        let dock = Self.showDockIcon
        let menuBar = Self.showMenuBarIcon || !dock

        let policy: NSApplication.ActivationPolicy = dock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
            // Changing the policy can push the app to the background; keep the window you're
            // working in (usually Settings) in front.
            DispatchQueue.main.async {
                NSApp.activate()
                NSApp.keyWindow?.makeKeyAndOrderFront(nil)
                self.settingsWindow?.makeKeyAndOrderFront(nil)
            }
        }
        quickPanel?.setStatusItemVisible(menuBar)
    }

    // MARK: - Settings window

    /// Opens the Settings window. A plain window owned here (instead of SwiftUI's `Settings`
    /// scene) so it can also be opened from the quick search panel, which isn't part of a scene.
    func showSettings() {
        if settingsWindow == nil {
            let controller = SettingsTabs.makeController(catalog: catalog, updater: updater) { [weak self] in
                self?.applyPreferences()
            }
            let window = NSWindow(contentViewController: controller)
            // The toolbar tabs set the title to the selected tab's name, like other Mac apps.
            window.title = String(localized: "Settings", comment: "Title of the Settings window.")
            window.styleMask = [.titled, .closable]
            window.toolbarStyle = .preference
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        // Always opens on General, also when the window was open before on another tab.
        if let tabs = settingsWindow?.contentViewController as? NSTabViewController, !(settingsWindow?.isVisible ?? false) {
            tabs.selectedTabViewItemIndex = 0
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
