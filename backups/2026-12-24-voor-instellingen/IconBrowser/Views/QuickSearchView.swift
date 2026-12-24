import SwiftUI
import AppKit
import ServiceManagement

/// Shared between the panel controller and the view: bumped every time the panel opens,
/// so the view can put the focus back in the search field.
@Observable
final class QuickPanelState {
    var openCount = 0
}

/// Contents of the quick search panel (menu bar icon or ⌥⇧⌘L): search for a logo and copy
/// the URL of one of its variants, without leaving the app you're working in.
struct QuickSearchView: View {
    let catalog: IconCatalog
    let panelState: QuickPanelState
    let onClose: () -> Void
    let onOpenMainWindow: () -> Void

    @AppStorage("quickCopyFormat") private var format: IconFormat = .png
    @State private var query = ""
    @State private var selectedID: IconEntry.ID?
    @State private var confirmation: String?
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginMessage: String?
    @FocusState private var isSearchFocused: Bool

    /// Kept short so typing stays fast; the main window shows everything.
    private let resultLimit = 50

    private var results: [IconEntry] {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return Array(IconEntry.search(catalog.icons, query: query).prefix(resultLimit))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            footer
        }
        .frame(width: 440, height: 460)
        .onAppear(perform: focusSearch)
        .onChange(of: panelState.openCount) { _, _ in
            launchAtLogin = SMAppService.mainApp.status == .enabled
            loginMessage = nil
            confirmation = nil
            focusSearch()
        }
        .onExitCommand(perform: onClose)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(text: $query) {
                Text("Search logos", comment: "Placeholder of the search field in the quick search panel.")
            }
            .textFieldStyle(.plain)
            .font(.title3)
            .focused($isSearchFocused)
            .onChange(of: query) { _, _ in selectedID = results.first?.id }
            .onKeyPress(.downArrow) { moveSelection(by: 1); return .handled }
            .onKeyPress(.upArrow) { moveSelection(by: -1); return .handled }
            .onSubmit(copySelectedStandard)

            Picker(selection: $format) {
                Text(verbatim: "PNG").tag(IconFormat.png)
                Text(verbatim: "SVG").tag(IconFormat.svg)
            } label: {
                Text("Format", comment: "Label of the PNG/SVG choice in the quick search panel.")
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .help(Text("File format of the copied link", comment: "Tooltip of the PNG/SVG choice in the quick search panel."))
        }
        .padding(12)
    }

    // MARK: - Results

    @ViewBuilder
    private var content: some View {
        if catalog.isLoading {
            ProgressView {
                Text("Loading icons…", comment: "Progress message while the icon catalogs are downloading.")
            }
        } else if query.trimmingCharacters(in: .whitespaces).isEmpty {
            Text("Search \(catalog.icons.count.formatted()) logos and copy a link.", comment: "Hint in the empty quick search panel. The variable is the formatted number of icons.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding()
        } else if results.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(results) { icon in
                            QuickResultRow(
                                icon: icon,
                                format: format,
                                isSelected: icon.id == selectedID,
                                onCopy: copy
                            )
                            .id(icon.id)
                            .onTapGesture { selectedID = icon.id }
                        }
                    }
                    .padding(6)
                }
                .onChange(of: selectedID) { _, newValue in
                    if let newValue { proxy.scrollTo(newValue) }
                }
            }
        }
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 12) {
            if let confirmation {
                Label {
                    Text(confirmation)
                } icon: {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                .font(.callout)
            } else {
                Button(action: onOpenMainWindow) {
                    Text("Open IconBrowser", comment: "Button in the quick search panel that opens the main window.")
                }
                .buttonStyle(.link)
            }
            Spacer()
            Toggle(isOn: $launchAtLogin) {
                Text("Open at Login", comment: "Checkbox in the quick search panel that starts the app when you log in.")
            }
            .toggleStyle(.checkbox)
            .onChange(of: launchAtLogin) { _, newValue in setLaunchAtLogin(newValue) }
            .help(loginMessage.map { Text($0) } ?? Text("Keeps the menu bar icon and ⌥⇧⌘L ready after you log in.", comment: "Tooltip of the Open at Login checkbox in the quick search panel."))

            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Quit", comment: "Button in the quick search panel that quits the app.")
            }
        }
        .controlSize(.small)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: - Actions

    private func focusSearch() {
        // The panel only becomes key right after it's ordered front, so focus on the next turn.
        DispatchQueue.main.async { isSearchFocused = true }
        selectedID = results.first?.id
    }

    private func moveSelection(by offset: Int) {
        guard !results.isEmpty else { return }
        let current = results.firstIndex { $0.id == selectedID } ?? (offset > 0 ? -1 : results.count)
        let next = min(max(current + offset, 0), results.count - 1)
        selectedID = results[next].id
    }

    /// Return copies the standard variant of the selected (or first) result.
    private func copySelectedStandard() {
        guard let icon = results.first(where: { $0.id == selectedID }) ?? results.first,
              let asset = icon.asset(label: icon.defaultVariantLabel, preferring: format) else { return }
        copy(asset)
    }

    private func copy(_ asset: IconAsset) {
        IconExport.copyLink(asset)
        confirmation = String(localized: "Link copied", comment: "Confirmation after copying an icon's link.")
        // Leave the confirmation visible for a moment, then get out of the way so you can paste.
        Task {
            try? await Task.sleep(for: .milliseconds(600))
            onClose()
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
                loginMessage = String(localized: "Allow IconBrowser in System Settings → General → Login Items.", comment: "Shown when macOS needs approval before the app can open at login.")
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

/// One search result: thumbnail, name, source and a copy button per available variant.
private struct QuickResultRow: View {
    let icon: IconEntry
    let format: IconFormat
    let isSelected: Bool
    let onCopy: (IconAsset) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var measuredTone: IconTone?

    private var isDark: Bool { colorScheme == .dark }

    private var standardTone: IconTone? {
        measuredTone ?? icon.thumbnailURL.flatMap { IconToneCache.tones[$0] }
    }

    var body: some View {
        HStack(spacing: 10) {
            // Same rules as the grid tiles: dark-mode variant for dark logos, single-colour logos tinted.
            RemoteImage(
                url: icon.thumbnailURL(darkMode: isDark, standardTone: standardTone),
                isTemplate: isDark && icon.source.isMonochrome,
                onLoad: icon.hasDarkModeVariant && standardTone == nil ? recordStandardTone : nil
            ) {
                RoundedRectangle(cornerRadius: 4).fill(.quaternary)
            }
            .foregroundStyle(.primary)
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(icon.title)
                    .lineLimit(1)
                Text(icon.source.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                ForEach(icon.variantLabels, id: \.self) { label in
                    if let asset = icon.asset(label: label, preferring: format) {
                        VariantCopyButton(icon: icon, label: label, asset: asset, requestedFormat: format) {
                            onCopy(asset)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : .clear)
        )
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "\(icon.title), \(icon.source.label)"))
    }

    private func recordStandardTone(_ image: NSImage) {
        guard let url = icon.thumbnailURL, let tone = IconTone.analyze(image) else { return }
        IconToneCache.tones[url] = tone
        measuredTone = tone
    }
}

/// "Copy the link of this variant". Light/Dark mean different things per source, so the button
/// shows a small preview of the variant on the background it's made for.
private struct VariantCopyButton: View {
    let icon: IconEntry
    let label: String
    let asset: IconAsset
    let requestedFormat: IconFormat
    let action: () -> Void

    /// `nil` for the standard version: it's already shown as the row's thumbnail.
    private var previewBackground: Color? {
        guard label != "Standard" else { return nil }
        return label == icon.source.darkModeVariantLabel ? .black : .white
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let previewBackground {
                    RemoteImage(url: icon.preferredAsset(label: label)?.url) {
                        Color.clear
                    }
                    .frame(width: 12, height: 12)
                    .padding(2)
                    .background(previewBackground, in: RoundedRectangle(cornerRadius: 3))
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(.separator))
                }
                Text(IconEntry.variantDisplayName(label))
                // Make a format fallback visible, e.g. Simple Icons only has SVG.
                if asset.format != requestedFormat {
                    Text(verbatim: asset.format.rawValue.uppercased())
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .help(Text(verbatim: asset.url.absoluteString))
        .accessibilityLabel(Text("Copy link to \(String(localized: IconEntry.variantDisplayName(label))) variant", comment: "Accessibility label of a copy button in the quick search panel. The variable is the variant name (Standard, Light or Dark)."))
    }
}
