import SwiftUI
import AppKit

/// The icon grid for "All Icons", a source or a category.
struct BrowseView: View {
    /// Icons to show, already filtered by scope and search query.
    let icons: [IconEntry]
    let query: String
    let hasSourceErrors: Bool
    let onOpen: (IconEntry) -> Void

    @State private var statusMessage: String?
    @State private var statusTimer: Timer?
    @State private var selectedID: IconEntry.ID?
    @State private var isKeyboardNavigating = false
    @State private var keyboardNavTimer: Timer?
    @FocusState private var isGridFocused: Bool

    /// Icon size of the tiles, set with the slider in the bottom bar (like Finder's icon view).
    @AppStorage(PreferenceKey.iconSize) private var iconSize = IconTileSize.standard

    var body: some View {
        VStack(spacing: 0) {
            if icons.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView {
                        Label {
                            Text("No Icons", comment: "Title shown when a source or category contains no icons.")
                        } icon: {
                            Image(systemName: "square.grid.3x3")
                        }
                    } description: {
                        Text("No icons were loaded here.", comment: "Explanation shown when a source or category contains no icons.")
                    }
                } else {
                    ContentUnavailableView.search(text: query)
                }
            } else {
                GeometryReader { geometry in
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVGrid(columns: IconTileSize.columns(for: iconSize), spacing: 16) {
                                ForEach(icons) { icon in
                                    IconButton(
                                        icon: icon,
                                        isSelected: icon.id == selectedID,
                                        onSelect: {
                                            // Ignore hover events during keyboard navigation
                                            guard !isKeyboardNavigating else { return }
                                            selectedID = icon.id
                                        },
                                        onOpen: { onOpen(icon) },
                                        onStatus: { statusMessage = $0 }
                                    )
                                    .id(icon.id)
                                }
                            }
                            .padding()
                            .environment(\.iconTileSize, iconSize)
                        }
                        .focusable()
                        .focusEffectDisabled()
                        .focused($isGridFocused)
                        .onAppear { isGridFocused = true }
                        .onKeyPress(.leftArrow) { moveSelection(by: -1, columns: columnsCount(for: geometry.size.width), proxy: proxy); return .handled }
                        .onKeyPress(.rightArrow) { moveSelection(by: 1, columns: columnsCount(for: geometry.size.width), proxy: proxy); return .handled }
                        .onKeyPress(.upArrow) { moveSelection(by: -columnsCount(for: geometry.size.width), columns: columnsCount(for: geometry.size.width), proxy: proxy); return .handled }
                        .onKeyPress(.downArrow) { moveSelection(by: columnsCount(for: geometry.size.width), columns: columnsCount(for: geometry.size.width), proxy: proxy); return .handled }
                        .onKeyPress(.return) {
                            openSelected()
                            return .handled
                        }
                        .onKeyPress(characters: ["c"], phases: .down) { press in
                            guard press.modifiers == .command else { return .ignored }
                            copySelected()
                            return .handled
                        }
                    }
                }
            }
            Divider()
            footer
        }
        // Announce status messages to VoiceOver when they appear, and clear after 3 seconds.
        .onChange(of: statusMessage) { _, newMessage in
            if let newMessage {
                announceToVoiceOver(newMessage)
                // Clear status message after 3 seconds
                statusTimer?.invalidate()
                statusTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { _ in
                    statusMessage = nil
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Text(
                "\(icons.count.formatted()) icons \(icons.count)",
                comment: "Number of icons. The first variable is the formatted count and is the only one displayed; the second is the same count as a number, used only to select the plural form."
            )
            if hasSourceErrors {
                // Orange only on the icon; the text keeps the secondary style for sufficient contrast.
                Label {
                    Text("Some sources unavailable", comment: "Footer warning that one or more icon sources failed to load.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .symbolRenderingMode(.multicolor)
            }
            Spacer()
            if let statusMessage {
                Text(statusMessage)
            }
            if !icons.isEmpty {
                sizeSlider
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(8)
    }

    /// Finder-style size slider: a small icon on the left, a large one on the right.
    private var sizeSlider: some View {
        HStack(spacing: 6) {
            Image(systemName: "square.grid.3x3.fill")
                .imageScale(.small)
            // Rounded in the binding instead of `step:`, which would draw tick marks (Finder has none).
            Slider(value: Binding(
                get: { iconSize },
                set: { iconSize = ($0 / IconTileSize.step).rounded() * IconTileSize.step }
            ), in: IconTileSize.range) {
                Text("Icon Size", comment: "Label and tooltip of the slider in the overview's bottom bar that makes the icons bigger or smaller.")
            }
            .labelsHidden()
            .controlSize(.mini)
            .frame(width: 96)
            Image(systemName: "square.grid.2x2.fill")
                .imageScale(.large)
        }
        .padding(.leading, 8)
        .help(Text("Icon Size", comment: "Label and tooltip of the slider in the overview's bottom bar that makes the icons bigger or smaller."))
    }

    /// Posts an accessibility announcement so VoiceOver reads the status message.
    private func announceToVoiceOver(_ message: String) {
        NSAccessibility.post(
            element: NSApp.mainWindow as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high]
        )
    }

    /// Calculate number of columns in the grid based on available width.
    private func columnsCount(for width: CGFloat) -> Int {
        let tileWidth = IconTileSize.tileWidth(for: iconSize)
        let spacing: CGFloat = 16
        let padding: CGFloat = 32 // .padding() on grid
        let availableWidth = width - padding
        return max(1, Int((availableWidth + spacing) / (tileWidth + spacing)))
    }

    /// Move selection by offset, wrapping at grid boundaries.
    private func moveSelection(by offset: Int, columns: Int, proxy: ScrollViewProxy) {
        guard !icons.isEmpty else { return }

        // Enable keyboard navigation mode (disables hover for 500ms)
        isKeyboardNavigating = true
        keyboardNavTimer?.invalidate()
        keyboardNavTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
            isKeyboardNavigating = false
        }

        // If nothing selected, select first item
        guard let currentIndex = icons.firstIndex(where: { $0.id == selectedID }) else {
            selectedID = icons.first?.id
            if let id = selectedID {
                proxy.scrollTo(id, anchor: .center)
            }
            return
        }

        let newIndex = currentIndex + offset

        // Clamp to valid range
        if newIndex >= 0 && newIndex < icons.count {
            selectedID = icons[newIndex].id
            proxy.scrollTo(icons[newIndex].id, anchor: .center)
        }
    }

    /// Open detail view for selected icon.
    private func openSelected() {
        guard let icon = icons.first(where: { $0.id == selectedID }) else { return }
        onOpen(icon)
    }

    /// Copy the selected icon (same as double-click behavior).
    private func copySelected() {
        guard let icon = icons.first(where: { $0.id == selectedID }) else { return }

        if icon.isSystemSymbol {
            // SF Symbol: copy name + image
            let symbolStyle = SymbolPreviewStyle.standard // Use default style
            let format = SymbolExport.copyNameAndImage(name: icon.name, style: symbolStyle)
            statusMessage = String(localized: "Name and image copied (\(format.label))", comment: "Confirmation after Cmd+C on SF Symbol. The variable is PNG or SVG.")
        } else {
            // Logo: copy image + link
            // Use the default asset for the current color scheme
            let darkMode = NSApp.effectiveAppearance.name == .darkAqua
            let tone = icon.thumbnailURL.flatMap { IconToneCache.tones[$0] }
            if let asset = icon.asset(label: icon.defaultVariantLabel(darkMode: darkMode, standardTone: tone), preferring: .svg) {
                Task {
                    do {
                        try await IconExport.copyToPasteboard(asset)
                        let format = asset.format.rawValue.uppercased()
                        statusMessage = String(localized: "Image and link copied (\(format))", comment: "Confirmation after Cmd+C on icon. The variable is the format (SVG, PNG, or WEBP).")
                    } catch {
                        statusMessage = String(localized: "Copy failed: \(error.localizedDescription)", comment: "Error after copying icon failed. The variable is the system error message.")
                    }
                }
            }
        }
    }
}
