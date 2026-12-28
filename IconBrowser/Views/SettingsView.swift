import AppKit
import SwiftUI
import ServiceManagement

/// Keys of the preferences shown in Settings, read by `AppDelegate` to apply them.
enum PreferenceKey {
    static let showDockIcon = "showDockIcon"
    static let showMenuBarIcon = "showMenuBarIcon"
}

// MARK: - Window

/// The Settings window's content (⌘, or the gear button in the quick search panel): one
/// toolbar tab per category, like the settings of other Mac apps. An AppKit tab view controller
/// (instead of SwiftUI's `Settings` scene) because the window is also opened from the quick
/// search panel, which isn't part of a scene.
enum SettingsTabs {
    /// The selected tab is restored the next time the window opens.
    private static let selectedTabKey = "settingsSelectedTab"

    @MainActor
    static func makeController(updater: AppUpdater, onChange: @escaping () -> Void) -> NSTabViewController {
        let controller = RememberingTabViewController()
        controller.tabStyle = .toolbar

        controller.addTabViewItem(tab(
            GeneralSettingsView(onChange: onChange),
            label: String(localized: "General", comment: "Settings tab with the Dock, menu bar and login options."),
            symbol: "gearshape"
        ))
        controller.addTabViewItem(tab(
            UpdateSettingsView(updater: updater),
            label: String(localized: "Updates", comment: "Settings tab with the automatic update options."),
            symbol: "arrow.triangle.2.circlepath"
        ))

        let saved = UserDefaults.standard.integer(forKey: selectedTabKey)
        controller.selectedTabViewItemIndex = controller.tabViewItems.indices.contains(saved) ? saved : 0
        controller.onSelect = { UserDefaults.standard.set($0, forKey: selectedTabKey) }
        return controller
    }

    @MainActor
    private static func tab(_ view: some View, label: String, symbol: String) -> NSTabViewItem {
        let hosting = NSHostingController(rootView: view)
        // The window takes the size of each tab's content, and animates between them.
        hosting.sizingOptions = [.preferredContentSize]
        // The tab view controller shows the selected tab's title as the window title.
        hosting.title = label
        let item = NSTabViewItem(viewController: hosting)
        item.label = label
        item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        return item
    }
}

/// Reports tab changes so the last selected tab can be restored.
private final class RememberingTabViewController: NSTabViewController {
    var onSelect: ((Int) -> Void)?

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        onSelect?(selectedTabViewItemIndex)
    }
}

// MARK: - General

/// Where the app shows up (Dock, menu bar) and whether it opens at login.
struct GeneralSettingsView: View {
    /// Called after a Dock or menu bar preference changed, so the app can apply it right away.
    let onChange: () -> Void

    @AppStorage(PreferenceKey.showDockIcon) private var showDockIcon = true
    @AppStorage(PreferenceKey.showMenuBarIcon) private var showMenuBarIcon = true
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginMessage: String?

    var body: some View {
        Form {
            Section {
                // At least one of the two stays on, otherwise you couldn't reach the app any more.
                Toggle(isOn: $showDockIcon) {
                    Text("Show in Dock", comment: "Setting: show the app icon in the Dock.")
                    Text("Turn off to use Icon Browser as a menu bar app. You can still open the main window from the menu bar panel.", comment: "Explanation below the Show in Dock setting.")
                }
                .disabled(showDockIcon && !showMenuBarIcon)

                Toggle(isOn: $showMenuBarIcon) {
                    Text("Show in Menu Bar", comment: "Setting: show the icon that opens the quick search panel in the menu bar.")
                    Text("The quick search panel also opens with ⌥⇧⌘L.", comment: "Explanation below the Show in Menu Bar setting.")
                }
                .disabled(showMenuBarIcon && !showDockIcon)
            } header: {
                Text("App Icon", comment: "Settings section header for where the app's icon appears (Dock, menu bar).")
            } footer: {
                if !showDockIcon || !showMenuBarIcon {
                    Text("The Dock and the menu bar can’t both be turned off.", comment: "Note in Settings when one of the two app locations is off.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Toggle(isOn: $launchAtLogin) {
                    Text("Open at Login", comment: "Checkbox in the quick search panel that starts the app when you log in.")
                    if let loginMessage {
                        Text(loginMessage)
                    }
                }
            } header: {
                Text("Startup", comment: "Settings section header for the Open at Login option.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: showDockIcon) { _, _ in onChange() }
        .onChange(of: showMenuBarIcon) { _, _ in onChange() }
        .onChange(of: launchAtLogin) { _, newValue in setLaunchAtLogin(newValue) }
        .onAppear {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                guard service.status != .enabled else { return }
                try service.register()
            } else {
                guard service.status == .enabled || service.status == .requiresApproval else { return }
                try service.unregister()
            }
            if service.status == .requiresApproval {
                loginMessage = String(localized: "Allow Icon Browser in System Settings → General → Login Items.", comment: "Shown when macOS needs approval before the app can open at login.")
                SMAppService.openSystemSettingsLoginItems()
            } else {
                loginMessage = nil
            }
        } catch {
            loginMessage = String(localized: "Couldn’t change Open at Login: \(error.localizedDescription)", comment: "Error when turning Open at Login on or off. The variable is the system error message.")
        }
        launchAtLogin = service.status == .enabled
    }
}

// MARK: - Updates

/// Sparkle's update preferences. "Automatically install" is the same setting as the
/// "Automatically download and install updates" checkbox in Sparkle's update alert.
struct UpdateSettingsView: View {
    @Bindable var updater: AppUpdater

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $updater.automaticallyChecksForUpdates) {
                    Text("Automatically Check for Updates", comment: "Setting: check GitHub for a newer version on launch and once a day.")
                }

                Toggle(isOn: $updater.automaticallyDownloadsUpdates) {
                    Text("Automatically Install Updates", comment: "Setting: download and install updates without asking first.")
                    Text("When off, you’re asked before an update is downloaded and before the app restarts.", comment: "Explanation below the Automatically Install Updates setting.")
                }
                .disabled(!updater.allowsAutomaticUpdates)
            } header: {
                Text("Automatic Updates", comment: "Settings section header for the automatic update options.")
            }

            Section {
                LabeledContent {
                    Button {
                        updater.checkForUpdates()
                    } label: {
                        Text("Check for Updates…", comment: "App menu, menu bar icon menu and Settings button that checks GitHub for a newer version.")
                    }
                    .disabled(!updater.canCheckForUpdates)
                } label: {
                    Text("Version \(updater.currentVersion)", comment: "Settings: the version of the app that's running. The variable is e.g. 1.0.2 (42).")
                    if let lastCheck = updater.lastUpdateCheckDate {
                        Text("Last checked \(lastCheck, format: .relative(presentation: .named))", comment: "Settings: when the app last checked for updates. The variable is a relative date, e.g. 2 hours ago.")
                    }
                }
            } header: {
                Text("Current Version", comment: "Settings section header for the running version and the Check for Updates button.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
