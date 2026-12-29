import SwiftUI
import AppKit

/// Shared between the panel controller and the view: bumped every time the panel opens,
/// so the view can put the focus back in the search field.
@Observable
final class QuickPanelState {
    var openCount = 0
}

/// Sizes shared by the panel window and its SwiftUI content.
enum QuickPanelMetrics {
    static let width: CGFloat = 440
    static let height: CGFloat = 460
    static let cornerRadius: CGFloat = 20

    static var windowSize: CGSize {
        CGSize(width: width, height: height)
    }
}

/// Contents of the quick search panel (menu bar icon or ⌥⇧⌘L): search for a logo and copy
/// the URL of one of its variants, without leaving the app you're working in.
struct QuickSearchView: View {
    let catalog: IconCatalog
    let panelState: QuickPanelState
    let onClose: () -> Void
    /// Opens the main window with the current search (empty: Home).
    let onOpenMainWindow: (String) -> Void
    let onOpenSettings: () -> Void

    @AppStorage("quickCopyFormat") private var format: IconFormat = .png
    /// SF Symbols in the results and the preview use the default style from Settings.
    @AppStorage(PreferenceKey.symbolStyle) private var symbolStyle = SymbolPreviewStyle.standard
    /// The preview opens logos in the default variant and format from Settings.
    @AppStorage(PreferenceKey.logoVariant) private var logoVariant = LogoVariantChoice.automatic
    @AppStorage(PreferenceKey.logoFormat) private var logoFormat = IconFormat.svg
    @State private var query = ""
    @State private var selectedID: IconEntry.ID?
    @State private var confirmation: String?
    /// The icon shown in the preview sheet (the same detail view as in the main window).
    @State private var previewIcon: IconEntry?
    @FocusState private var isSearchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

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
        .environment(\.symbolPreviewStyle, symbolStyle)
        .frame(width: QuickPanelMetrics.width, height: QuickPanelMetrics.height)
        // Grab the panel anywhere that isn't a control (header, footer, empty space) to move it.
        .background(WindowDragArea())
        .modifier(QuickPanelBackground())
        // The panel has no title bar; use the whole window, top to bottom.
        .ignoresSafeArea()
        .onAppear(perform: focusSearch)
        .onChange(of: panelState.openCount) { _, _ in
            confirmation = nil
            previewIcon = nil
            focusSearch()
        }
        .onExitCommand(perform: onClose)
        .sheet(item: $previewIcon) { icon in
            // Experiment: glass preview in the panel. Set to `false` to go back to the opaque sheet.
            IconDetailView(icon: icon, systemColorScheme: colorScheme, usesGlassBackground: true)
                .environment(\.symbolPreviewStyle, symbolStyle)
                .environment(\.logoPreviewStyle, LogoPreviewStyle(variant: logoVariant, format: logoFormat))
        }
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
            // ⌘Y shows the preview, the Quick Look shortcut on the Mac.
            .onKeyPress(characters: ["y"], phases: .down) { press in
                guard press.modifiers == .command else { return .ignored }
                previewSelected()
                return .handled
            }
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
            Text("Search \(catalog.icons.count.formatted()) logos and SF Symbols, and copy a link or name.", comment: "Hint in the empty quick search panel. The variable is the formatted number of logos and symbols.")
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
                                onCopy: copy,
                                onCopyName: copyName,
                                onSingleTap: {
                                    selectedID = icon.id
                                    previewIcon = icon
                                },
                                onDoubleTap: {
                                    selectedID = icon.id
                                    if icon.isSystemSymbol {
                                        copyName(icon.name)
                                    } else if let asset = icon.asset(label: icon.defaultVariantLabel, preferring: format) {
                                        copy(asset)
                                    }
                                }
                            )
                            .id(icon.id)
                            .help(Text("Double-click to copy, single-click for preview", comment: "Tooltip of a result row in the quick search panel."))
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
            Button {
                onOpenMainWindow(query)
            } label: {
                Text("Open Icon Browser", comment: "Button in the quick search panel that opens the main window.")
            }
            .buttonStyle(.link)
            Spacer()
            if let confirmation {
                Text(confirmation)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            // Just the gear, no button chrome. Quit lives in the menu bar icon's right-click menu.
            Button(action: onOpenSettings) {
                Image(systemName: "gearshape")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .help(Text("Settings…", comment: "Button in the quick search panel and app menu item that opens the Settings window."))
            .accessibilityLabel(Text("Settings…", comment: "Button in the quick search panel and app menu item that opens the Settings window."))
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

    /// Return copies the standard variant of the selected (or first) result, or the name of
    /// an SF Symbol.
    private func copySelectedStandard() {
        guard let icon = results.first(where: { $0.id == selectedID }) ?? results.first else { return }
        if icon.isSystemSymbol {
            copyName(icon.name)
        } else if let asset = icon.asset(label: icon.defaultVariantLabel, preferring: format) {
            copy(asset)
        }
    }

    private func copy(_ asset: IconAsset) {
        Task {
            do {
                try await IconExport.copyToPasteboard(asset)
                let format = asset.format.rawValue.uppercased()
                showConfirmation(String(localized: "Image and link copied (\(format))", comment: "Confirmation after copying an icon image and link. The variable is the format (SVG, PNG, or WEBP)."))
            } catch {
                showConfirmation(String(localized: "Copy failed", comment: "Error when copying failed in quick search panel."))
            }
        }
    }

    private func copyName(_ name: String) {
        let format = SymbolExport.copyNameAndImage(name: name, style: symbolStyle)
        showConfirmation(String(localized: "Name and image copied (\(format.label))", comment: "Confirmation after copying an SF Symbol's name and image. The variable is PNG or SVG."))
    }

    private func showConfirmation(_ message: String) {
        confirmation = message
        // The panel stays open (it floats while you work in other apps); the confirmation
        // clears after 3 seconds (consistent with main window status messages).
        let shown = confirmation
        Task {
            try? await Task.sleep(for: .seconds(3))
            if confirmation == shown { confirmation = nil }
        }
    }

    private func previewSelected() {
        previewIcon = results.first(where: { $0.id == selectedID }) ?? results.first
    }
}

/// The panel's background: regular Liquid Glass on macOS 26 and later (like Spotlight), the
/// standard regular material before that. Both adapt to Reduce Transparency and Increase
/// Contrast on their own.
///
/// The glass sits *behind* the content (HIG: don't use Liquid Glass in the content layer),
/// so text and logo previews keep their real colours. The regular variant, not clear, because
/// the panel is mostly text.
private struct QuickPanelBackground: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: QuickPanelMetrics.cornerRadius, style: .continuous)

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            content
                .background {
                    Color.clear.glassEffect(.regular, in: shape)
                }
                .clipShape(shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .clipShape(shape)
        }
    }
}

/// An invisible area that moves the window when you drag it. SwiftUI's hosting view keeps
/// mouse-downs for itself, so `isMovableByWindowBackground` alone doesn't work here.
private struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DragView: NSView {
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

/// One search result: thumbnail, name, source and a copy button per available variant
/// (for an SF Symbol: one button that copies its name).
private struct QuickResultRow: View {
    let icon: IconEntry
    let format: IconFormat
    let isSelected: Bool
    let onCopy: (IconAsset) -> Void
    let onCopyName: (String) -> Void
    let onSingleTap: () -> Void
    let onDoubleTap: () -> Void
    @Environment(\.symbolPreviewStyle) private var symbolStyle

    @State private var tapCount = 0
    @State private var tapTimer: Timer?

    @Environment(\.colorScheme) private var colorScheme
    @State private var measuredTone: IconTone?

    private var isDark: Bool { colorScheme == .dark }

    private var standardTone: IconTone? {
        measuredTone ?? icon.thumbnailURL.flatMap { IconToneCache.tones[$0] }
    }

    var body: some View {
        HStack(spacing: 10) {
            Group {
                if icon.isSystemSymbol {
                    SystemSymbolImage(name: icon.name, style: symbolStyle ?? .standard)
                } else {
                    // Same rules as the grid tiles: dark-mode variant for dark logos, single-colour logos tinted.
                    RemoteImage(
                        url: icon.thumbnailURL(darkMode: isDark, standardTone: standardTone),
                        isTemplate: isDark && icon.source.isMonochrome,
                        onLoad: icon.hasDarkModeVariant && standardTone == nil ? recordStandardTone : nil
                    ) {
                        RoundedRectangle(cornerRadius: 4).fill(.quaternary)
                    }
                }
            }
            .foregroundStyle(.primary)
            .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(icon.title)
                    .lineLimit(1)
                    .help(Text(verbatim: icon.title))
                Text(icon.source.label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                if icon.isSystemSymbol {
                    Button {
                        onCopyName(icon.name)
                    } label: {
                        Text("Copy Name", comment: "Menu item and button that copies an SF Symbol's name, e.g. speaker.plus.")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(Text(verbatim: icon.name))
                }
                ForEach(icon.variantLabels, id: \.self) { label in
                    if let asset = icon.asset(label: label, preferring: format) {
                        VariantCopyButton(icon: icon, label: label, asset: asset, requestedFormat: format) {
                            onCopy(asset)
                        }
                    }
                }
            }
            // The copy buttons keep their full width (e.g. "Dark PNG" when SVG isn't available);
            // when space runs out, the name truncates instead.
            .fixedSize()
            .layoutPriority(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : .clear)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            tapCount += 1
            tapTimer?.invalidate()

            if tapCount == 1 {
                // Wait 250ms to see if second tap comes
                tapTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { _ in
                    onSingleTap()
                    tapCount = 0
                }
            } else if tapCount == 2 {
                // Double tap detected - copy immediately
                tapTimer?.invalidate()
                tapCount = 0
                onDoubleTap()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: "\(icon.title), \(icon.source.label)"))
        .accessibilityHint(Text("Double-click to copy, single-click for preview", comment: "Accessibility hint for quick search result rows."))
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

#Preview {
    let catalog = IconCatalog()
    return QuickSearchView(
        catalog: catalog,
        panelState: QuickPanelState(),
        onClose: {},
        onOpenMainWindow: { _ in },
        onOpenSettings: {}
    )
    .task { await catalog.load() }
    .padding(30)
    // A colourful backdrop, so the glass has something to blur in the preview.
    .background(LinearGradient(colors: [.orange, .pink, .blue], startPoint: .topLeading, endPoint: .bottomTrailing))
}
