import SwiftUI
import ServiceManagement

/// Keys of the preferences shown in `SettingsView`, read by `AppDelegate` to apply them.
enum PreferenceKey {
    static let showDockIcon = "showDockIcon"
    static let showMenuBarIcon = "showMenuBarIcon"
}

/// The Settings window (⌘, or the gear button in the quick search panel).
struct SettingsView: View {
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
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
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
