import AppKit
import SwiftUI
import ServiceManagement

/// Keys of the preferences shown in Settings, read by `AppDelegate` to apply them.
enum PreferenceKey {
    static let showDockIcon = "showDockIcon"
    static let showMenuBarIcon = "showMenuBarIcon"
    /// Default SF Symbols style (Settings → Rendering), as JSON.
    static let symbolStyle = "symbolStyle"
    /// Default logo variant and format (Settings → Rendering).
    static let logoVariant = "logoVariant"
    static let logoFormat = "logoFormat"
    /// Icon size in the grids (the slider in the overview's bottom bar).
    static let iconSize = "iconSize"
    /// Enabled icon sources (Settings → Sources), as JSON set of raw values.
    static let enabledSources = "enabledSources"
}

// MARK: - Window

/// The Settings window's content (⌘, or the gear button in the quick search panel): one
/// toolbar tab per category, like the settings of other Mac apps. An AppKit tab view controller
/// (instead of SwiftUI's `Settings` scene) because the window is also opened from the quick
/// search panel, which isn't part of a scene.
enum SettingsTabs {
    @MainActor
    static func makeController(catalog: IconCatalog, updater: AppUpdater, onChange: @escaping () -> Void) -> NSTabViewController {
        let controller = NSTabViewController()
        controller.tabStyle = .toolbar

        let sourcePreferences = SourcePreferences.shared

        controller.addTabViewItem(tab(
            GeneralSettingsView(onChange: onChange)
                .environment(sourcePreferences),
            label: String(localized: "General", comment: "Settings tab with the Dock, menu bar and login options."),
            symbol: "gearshape"
        ))
        controller.addTabViewItem(tab(
            RenderingSettingsView()
                .environment(sourcePreferences),
            label: String(localized: "Rendering", comment: "Settings tab with the default variant and format of icons and the default style and copy options of SF Symbols."),
            symbol: "paintpalette"
        ))
        controller.addTabViewItem(tab(
            SourcesSettingsView(catalog: catalog)
                .environment(sourcePreferences),
            label: String(localized: "Sources", comment: "Settings tab for enabling/disabling icon sources."),
            symbol: "square.grid.3x3"
        ))
        controller.addTabViewItem(tab(
            UpdateSettingsView(updater: updater)
                .environment(sourcePreferences),
            label: String(localized: "Updates", comment: "Settings tab with the automatic update options."),
            symbol: "arrow.triangle.2.circlepath"
        ))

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

// MARK: - Rendering

/// Defaults for how icons and SF Symbols are shown and copied everywhere in the app: grids,
/// search results, the quick search panel and the detail sheet's starting point. The toolbar's
/// paint palette button changes the SF Symbols style for one grid only, until you reset it.
struct RenderingSettingsView: View {
    @AppStorage(PreferenceKey.logoVariant) private var logoVariant = LogoVariantChoice.automatic
    @AppStorage(PreferenceKey.logoFormat) private var logoFormat = IconFormat.svg
    @AppStorage(PreferenceKey.symbolStyle) private var symbolStyle = SymbolPreviewStyle.standard

    // "Copy Image" of SF Symbols (the same settings as Copy Image As…).
    @AppStorage(SymbolCopySettings.formatKey) private var copyFormat = SymbolImageFormat.png
    @AppStorage(SymbolCopySettings.pointSizeKey) private var copyPointSize = 100.0
    @AppStorage(SymbolCopySettings.pixelScaleKey) private var copyPixelScale = 2.0
    @AppStorage(SymbolCopySettings.symbolScaleKey) private var copySymbolScale = SymbolImageScale.medium

    private var logoStyle: Binding<LogoPreviewStyle> {
        Binding(
            get: { LogoPreviewStyle(variant: logoVariant, format: logoFormat) },
            set: { logoVariant = $0.variant; logoFormat = $0.format }
        )
    }

    private var isDefault: Bool {
        logoVariant == .automatic && logoFormat == .svg && symbolStyle == .standard
            && copyFormat == .png && copyPointSize == 100 && copyPixelScale == 2 && copySymbolScale == .medium
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                LogoStyleSection(style: logoStyle) {
                    Text("Icons", comment: "Settings → Rendering: section header for the logo collections.")
                }

                SymbolStyleSections(style: $symbolStyle) {
                    Text("SF Symbols", comment: "Settings tab with the default rendering mode, weight and colours of SF Symbols.")
                }

                Section {
                    Picker(selection: $copyFormat) {
                        ForEach(SymbolImageFormat.allCases) { format in
                            Text(verbatim: format.label).tag(format)
                        }
                    } label: {
                        Label {
                            Text("Copy As", comment: "Label of the file format picker in Copy Image As.")
                        } icon: {
                            Image(systemName: "doc.on.doc")
                        }
                    }

                    TextField(value: $copyPointSize, format: .number.precision(.fractionLength(0...1))) {
                        Label {
                            Text("Point Size", comment: "Label of the point size field in Copy Image As.")
                        } icon: {
                            Image(systemName: "textformat.size")
                        }
                    }

                    TextField(value: $copyPixelScale, format: .number.precision(.fractionLength(0...1))) {
                        Label {
                            Text("Pixel Scale", comment: "Label of the pixel scale field in Copy Image As (1 = 1 pixel per point, 2 = Retina).")
                        } icon: {
                            Image(systemName: "square.grid.3x3")
                        }
                    }
                    // SVG is a vector format: it has no pixels.
                    .disabled(copyFormat == .svg)

                    Picker(selection: $copySymbolScale) {
                        ForEach(SymbolImageScale.allCases) { scale in
                            scale.label.tag(scale)
                        }
                    } label: {
                        Label {
                            Text("Symbol Scale", comment: "Label of the symbol scale picker in Copy Image As.")
                        } icon: {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                        }
                    }
                } footer: {
                    Text("Used by Copy Image; Copy Image As… changes the same settings.", comment: "Footer below the SF Symbols copy settings.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button {
                    logoVariant = .automatic
                    logoFormat = .svg
                    symbolStyle = .standard
                    copyFormat = .png
                    copyPointSize = 100
                    copyPixelScale = 2
                    copySymbolScale = .medium
                } label: {
                    Text("Reset", comment: "Button in the SF Symbols style popover that restores the default rendering mode, weight and colours.")
                }
                .disabled(isDefault)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Sources

/// Toggle icon sources on/off to control which sources are loaded and displayed.
/// Disabled sources don't appear in the Home view, sidebar, or search results.
struct SourcesSettingsView: View {
    let catalog: IconCatalog
    @Environment(SourcePreferences.self) private var preferences

    var body: some View {
        Form {
            Section {
                ForEach(IconSource.allCases.filter { $0.isLogoCollection }.sorted(by: { $0.label < $1.label })) { source in
                    sourceToggle(for: source)
                }
            } header: {
                Text("Icon Collections", comment: "Settings section header for icon collection sources (Dashboard Icons, selfh.st, etc.).")
            }

            Section {
                sourceToggle(for: .sfSymbols)
            } header: {
                Text("System Symbols", comment: "Settings section header for SF Symbols source.")
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func sourceToggle(for source: IconSource) -> some View {
        let isEnabled = Binding(
            get: { preferences.isEnabled(source) },
            set: { preferences.setEnabled(source, $0) }
        )

        Toggle(isOn: isEnabled) {
            HStack(spacing: 12) {
                SourceLogo(source: source, size: 20)

                VStack(alignment: .leading, spacing: 2) {
                    Text(source.label)
                    Text("\(catalog.count(for: source)) icons", comment: "Shows number of icons available in a source. The variable is e.g. 1,902.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .disabled(preferences.enabledSources.count == 1 && preferences.isEnabled(source))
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
