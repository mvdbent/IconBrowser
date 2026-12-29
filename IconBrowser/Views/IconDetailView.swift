import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct IconDetailView: View {
    let icon: IconEntry
    /// The appearance of the main window. The sheet's own `colorScheme` can't be used,
    /// because it reflects the forced appearance once a Light/Dark variant is selected.
    let systemColorScheme: ColorScheme
    /// Experiment (quick search panel only): a glass sheet like the panel. The large preview
    /// sits directly on the glass; the variant thumbnails keep their black/white plates.
    var usesGlassBackground = false
    @Environment(\.dismiss) private var dismiss

    @State private var selectedLabel: String?
    @State private var selectedFormat: IconFormat?
    @State private var statusMessage: String?
    @State private var statusTimer: Timer?
    @State private var isBusy = false
    /// Measured brightness per image URL, filled in as the preview and variant thumbnails load.
    @State private var tones: [URL: IconTone] = [:]
    /// SF Symbols preview only; not saved, and the copied name doesn't depend on it.
    /// Starts from the grid's style (toolbar paint palette button) when there is one.
    @State private var symbolStyle = SymbolPreviewStyle.standard
    @State private var isCopyImageAsPresented = false
    @Environment(\.symbolPreviewStyle) private var gridSymbolStyle
    /// Logos open in the variant and format of the grid (or the default from Settings).
    @Environment(\.logoPreviewStyle) private var logoStyle

    private var activeLabel: String {
        if let selectedLabel, icon.variantLabels.contains(selectedLabel) { return selectedLabel }
        // Opens on the same variant as the tile: in dark mode the dark-mode one, if the
        // standard icon is dark (measured by the tile, or here once the standard preview loads).
        let standardTone = icon.thumbnailURL.flatMap { IconToneCache.tones[$0] ?? tones[$0] }
        return icon.defaultVariantLabel(darkMode: isSystemDark, standardTone: standardTone)
    }

    private var isSystemDark: Bool {
        systemColorScheme == .dark
    }

    private var availableFormats: [IconFormat] {
        IconFormat.allCases.filter { icon.asset(label: activeLabel, format: $0) != nil }
    }

    private var activeFormat: IconFormat {
        if let selectedFormat, availableFormats.contains(selectedFormat) { return selectedFormat }
        return availableFormats.first ?? .svg
    }

    private var previewURL: URL? {
        icon.preferredAsset(label: activeLabel)?.url
    }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(icon.title)
                        .font(.title2.bold())
                    Text(icon.source.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Close", comment: "Accessibility label of the button that closes the icon detail sheet."))
                .keyboardShortcut(.cancelAction)
            }

            if icon.isSystemSymbol {
                SystemSymbolImage(name: icon.name, style: symbolStyle)
                    .frame(width: 128, height: 128)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        performSymbolCopy()
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: icon.name))
                    .accessibilityAddTraits(.isImage)
                    .accessibilityHint(Text("Double-click to copy name and image", comment: "Accessibility hint for SF Symbol preview in detail sheet."))
                symbolControls
                symbolInfo
                symbolActions
            } else {
                logoDetails
                    .onAppear {
                        if let key = logoStyle.variant.variantKey, icon.variantLabels.contains(key) {
                            selectedLabel = key
                        }
                        selectedFormat = logoStyle.format
                    }
                logoActions
            }
        }
        .padding(24)
        // The same width for logos and SF Symbols, so the grouped controls fit.
        .frame(width: 380)
        .modifier(GlassSheetBackground(isEnabled: usesGlassBackground))
        // For a Light/Dark variant, switch the sheet to the appearance that contrasts with
        // the icon, so you can judge it against a real background.
        .preferredColorScheme(previewColorScheme)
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

    /// The confirmation of the last action ("Name copied", "Saved"), left of the buttons.
    /// Always takes its space, so nothing grows (and jumps) when it appears.
    private var statusText: some View {
        Text(statusMessage ?? " ")
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .opacity(statusMessage == nil ? 0 : 1)
            .accessibilityHidden(statusMessage == nil)
    }

    // MARK: SF Symbols

    /// Rendering mode, weight and colours of the preview (the same form as the toolbar's).
    private var symbolControls: some View {
        SymbolStyleForm(style: $symbolStyle, allowsMulticolor: icon.supportsMulticolor)
            // The sheet already has its own margins.
            .padding(.horizontal, -20)
            .padding(.vertical, -12)
            .onAppear {
                guard let gridSymbolStyle else { return }
                symbolStyle = gridSymbolStyle
                // Multicolor from the grid doesn't apply to a symbol without its own colours.
                if symbolStyle.mode == .multicolor && !icon.supportsMulticolor {
                    symbolStyle.mode = .monochrome
                }
            }
    }

    /// Where the symbol is available and its categories ("Available Since:" followed by tags),
    /// and Apple's usage restriction (if any) as a callout that stands out.
    @ViewBuilder
    private var symbolInfo: some View {
        let platforms = icon.availabilityEntries
        let tags = icon.categories.map(SFSymbolCategory.displayName(for:))
        if !platforms.isEmpty || !tags.isEmpty {
            // Left-aligned with the form; the platforms below their label, the tags next to it.
            VStack(alignment: .leading, spacing: 10) {
                if !platforms.isEmpty {
                    SymbolInfoRow(
                        title: Text("Available Since:", comment: "Detail sheet of an SF Symbol: label before the first OS versions that have the symbol."),
                        items: platforms,
                        stacked: true
                    )
                }
                if !tags.isEmpty {
                    SymbolInfoRow(
                        title: Text("Tags:", comment: "Detail sheet of an SF Symbol: label before its SF Symbols categories."),
                        items: tags
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let usageNote = icon.usageNote {
            UsageRestrictionCallout(note: usageNote)
        }
    }

    /// One row: the confirmation on the left; on the right the blue Copy Name (how code refers
    /// to the symbol) and a chevron button with the image actions, in the style shown here.
    private var symbolActions: some View {
        HStack(spacing: 8) {
            statusText
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                let format = SymbolExport.copyNameAndImage(name: icon.name, style: symbolStyle)
                statusMessage = String(localized: "Name and image copied (\(format.label))", comment: "Confirmation after Copy of an SF Symbol: its name as text and the symbol as an image. The variable is PNG or SVG.")
            } label: {
                Text("Copy", comment: "Button that copies an SF Symbol's name and image.")
            }
            // The main action for SF Symbols: the name is what code uses.
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("c", modifiers: .command)

            Menu {
                Button(action: copySymbolImage) {
                    Text("Copy Image", comment: "Button and menu item that copies an SF Symbol as an image (PNG or SVG).")
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                Button {
                    isCopyImageAsPresented = true
                } label: {
                    Text("Copy Image As…", comment: "Menu item that opens the options for copying an SF Symbol as PNG or SVG.")
                }
                .keyboardShortcut("c", modifiers: [.command, .shift, .option])
                Divider()
                Button(action: saveSymbolImage) {
                    Text("Save Image As…", comment: "Menu item that saves an SF Symbol to a PNG or SVG file.")
                }
                .keyboardShortcut("s", modifiers: .command)
            } label: {
                // As text (not a bare Image), so the button gets the same height as Copy.
                Text(Image(systemName: "chevron.down"))
                    .font(.body)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(Text("More Options", comment: "Tooltip and accessibility label of the chevron button next to Copy Name with Copy Image, Copy Image As and Save Image As."))
            .accessibilityLabel(Text("More Options", comment: "Tooltip and accessibility label of the chevron button next to Copy Name with Copy Image, Copy Image As and Save Image As."))
        }
        // Like the dialog buttons in Copy Image As.
        .controlSize(.large)
        // ⇧⌘C, ⌥⇧⌘C and ⌘S. The menu items only show these shortcuts: items of a closed menu
        // don't respond to them, so these hidden buttons do the work (and nothing fires twice).
        .background {
            Group {
                Button("", action: copySymbolImage)
                    .keyboardShortcut("c", modifiers: [.command, .shift])
                Button("") { isCopyImageAsPresented = true }
                    .keyboardShortcut("c", modifiers: [.command, .shift, .option])
                Button("", action: saveSymbolImage)
                    .keyboardShortcut("s", modifiers: .command)
            }
            .hidden()
            .accessibilityHidden(true)
        }
        .sheet(isPresented: $isCopyImageAsPresented) {
            CopyImageAsSheet(symbolName: icon.name, style: symbolStyle) { statusMessage = $0 }
        }
    }

    /// Copies the symbol in the format last chosen in Copy Image As (PNG by default).
    private func copySymbolImage() {
        let settings = SymbolCopySettings.saved
        let copied = SymbolExport.copyImage(name: icon.name, style: symbolStyle, settings: settings)
        statusMessage = copied
            ? String(localized: "Image copied as \(settings.format.label)", comment: "Confirmation after copying an SF Symbol as an image. The variable is PNG or SVG.")
            : String(localized: "Couldn’t copy the image", comment: "Error when an SF Symbol couldn't be rendered for copying.")
    }

    /// Saves the symbol to a PNG or SVG file (save panel with the Copy Image As options).
    private func saveSymbolImage() {
        Task {
            guard let result = await SymbolExport.save(name: icon.name, style: symbolStyle) else { return }
            statusMessage = result.saved
                ? String(localized: "Saved as \(result.format.label)", comment: "Confirmation after saving an SF Symbol to a file. The variable is PNG or SVG.")
                : String(localized: "Couldn’t save the image", comment: "Error when an SF Symbol couldn't be rendered or written to a file.")
        }
    }

    // MARK: Logos

    /// The last row of the sheet: the confirmation on the left; Copy (image and link) and
    /// Save As on the right.
    private var logoActions: some View {
        HStack(spacing: 12) {
            statusText
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                Task { await copyToClipboard() }
            } label: {
                Text("Copy", comment: "Button that copies the icon image and its link.")
            }
            // The main action, like Copy Name for SF Symbols.
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("c", modifiers: .command)
            .disabled(isBusy)

            Button {
                Task { await saveAs() }
            } label: {
                Text("Save As…", comment: "Menu item and button that saves the icon to a file.")
            }
            .keyboardShortcut("s", modifiers: .command)
            .disabled(isBusy || icon.asset(label: activeLabel, format: activeFormat) == nil)
        }
        .controlSize(.large)
    }

    @ViewBuilder
    private var logoDetails: some View {
        // Single-colour logos (Simple Icons) are drawn in the text colour in dark mode,
        // like on the tiles; Copy and Save still use the original black file.
        RemoteImage(
            url: previewURL,
            isTemplate: isSystemDark && icon.source.isMonochrome,
            onLoad: recordTone(for: previewURL)
        ) {
            ProgressView()
        }
        .frame(width: 128, height: 128)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            Task { await performLogoCopy() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(
            "Preview of \(icon.title), variant \(String(localized: IconEntry.variantDisplayName(activeLabel)))",
            comment: "Accessibility label of the large icon preview. The first variable is the icon name, the second the variant name (Standard, Light or Dark)."
        ))
        .accessibilityAddTraits(.isImage)
        .accessibilityHint(Text("Double-click to copy image and link", comment: "Accessibility hint for logo preview in detail sheet."))

        // Variant and format in the system's grouped style, like the SF Symbols controls.
        if icon.variantLabels.count > 1 || !availableFormats.isEmpty {
            Form {
                Section {
                    if icon.variantLabels.count > 1 {
                        LabeledContent {
                            HStack(spacing: 10) {
                                ForEach(icon.variantLabels, id: \.self) { label in
                                    let url = icon.preferredAsset(label: label)?.url
                                    VariantThumbnail(
                                        url: url,
                                        label: label,
                                        tone: url.flatMap { tones[$0] },
                                        isSelected: activeLabel == label,
                                        onLoad: recordTone(for: url)
                                    ) {
                                        selectedLabel = label
                                    }
                                }
                            }
                        } label: {
                            Label {
                                Text("Variant", comment: "Detail sheet of a logo: label of the Standard/Light/Dark variant choice.")
                            } icon: {
                                Image(systemName: "circle.lefthalf.filled")
                            }
                        }
                    }

                    if availableFormats.count > 1 {
                        Picker(selection: Binding(
                            get: { activeFormat },
                            set: { selectedFormat = $0 }
                        )) {
                            ForEach(availableFormats) { format in
                                Text(verbatim: format.rawValue.uppercased()).tag(format)
                            }
                        } label: {
                            Label {
                                Text("Format", comment: "Label of the picker that chooses the file format (SVG, PNG, WebP).")
                            } icon: {
                                Image(systemName: "doc")
                            }
                        }
                    } else if let only = availableFormats.first {
                        LabeledContent {
                            Text(verbatim: only.rawValue.uppercased())
                        } label: {
                            Label {
                                Text("Format", comment: "Label of the picker that chooses the file format (SVG, PNG, WebP).")
                            } icon: {
                                Image(systemName: "doc")
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            .scrollContentBackground(.hidden)
            .fixedSize(horizontal: false, vertical: true)
            // The sheet already has its own margins.
            .padding(.horizontal, -20)
            .padding(.vertical, -12)
        }

        // Categories and aliases as tags, like "Available Since:" and "Tags:" for SF Symbols.
        let tags = icon.categories.map(IconEntry.categoryDisplayName).filter { !$0.isEmpty }
        // Aliases that just repeat the name (e.g. "Adobe" for Adobe) add nothing.
        let aliases = icon.aliases.filter {
            !$0.isEmpty && $0.caseInsensitiveCompare(icon.title) != .orderedSame && $0.caseInsensitiveCompare(icon.name) != .orderedSame
        }
        if !tags.isEmpty || !aliases.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                if !tags.isEmpty {
                    SymbolInfoRow(
                        title: Text("Tags:", comment: "Detail sheet of an SF Symbol: label before its SF Symbols categories."),
                        items: tags,
                        stacked: true
                    )
                }
                if !aliases.isEmpty {
                    SymbolInfoRow(
                        title: Text("Aliases:", comment: "Detail sheet of a logo: label before other names the icon is known by."),
                        items: aliases,
                        stacked: true
                    )
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // Always return an explicit value: on macOS, switching back to `nil`
    // doesn't reliably restore the system appearance of the sheet.
    private var previewColorScheme: ColorScheme {
        guard activeLabel == "Light" || activeLabel == "Dark",
              let previewURL,
              let tone = tones[previewURL] else {
            return systemColorScheme
        }
        return tone.contrastingColorScheme
    }

    private func recordTone(for url: URL?) -> (NSImage) -> Void {
        { image in
            guard let url, tones[url] == nil, let tone = IconTone.analyze(image) else { return }
            tones[url] = tone
        }
    }

    /// Posts an accessibility announcement so VoiceOver reads the status message.
    private func announceToVoiceOver(_ message: String) {
        NSAccessibility.post(
            element: NSApp.mainWindow as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.high]
        )
    }

    @MainActor
    private func copyToClipboard() async {
        isBusy = true
        defer { isBusy = false }
        guard let asset = icon.asset(label: activeLabel, format: activeFormat) else {
            statusMessage = String(localized: "No image available", comment: "Error when the selected icon variant has no image to copy.")
            return
        }
        do {
            try await IconExport.copyToPasteboard(asset)
            let format = activeFormat.rawValue.uppercased()
            statusMessage = String(localized: "link and image copied (\(format))", comment: "Confirmation after copying an icon link and image. The variable is the format (SVG, PNG, or WEBP).")
        } catch {
            statusMessage = String(localized: "Copy failed: \(error.localizedDescription)", comment: "Error after copying an icon failed. The variable is the system error message.")
        }
    }

    @MainActor
    private func saveAs() async {
        guard let asset = icon.asset(label: activeLabel, format: activeFormat) else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            if try await IconExport.save(asset, suggestedName: "\(icon.name).\(activeFormat.rawValue)") {
                statusMessage = String(localized: "Saved", comment: "Confirmation after saving an icon to a file.")
            }
        } catch {
            statusMessage = String(localized: "Save failed: \(error.localizedDescription)", comment: "Error after saving an icon failed. The variable is the system error message.")
        }
    }

    /// Performs the copy action when user double-clicks the SF Symbol preview.
    /// Copies both the symbol name and image.
    private func performSymbolCopy() {
        let format = SymbolExport.copyNameAndImage(name: icon.name, style: symbolStyle)
        statusMessage = String(localized: "Name and image copied (\(format.label))", comment: "Confirmation after double-clicking SF Symbol preview to copy.")
    }

    /// Performs the copy action when user double-clicks the logo preview.
    /// Copies both the image and CDN link.
    @MainActor
    private func performLogoCopy() async {
        await copyToClipboard()
    }
}

/// Experiment: replaces the sheet's opaque background with regular Liquid Glass (macOS 26+)
/// or the regular material before that. Off by default; the main window keeps the opaque sheet.
///
/// Only in light appearance: when the sheet is dark (dark mode, or a variant made for dark
/// backgrounds is selected) it gets a solid black background instead of dark glass, so light
/// logos are shown against real black.
private struct GlassSheetBackground: ViewModifier {
    let isEnabled: Bool

    /// The sheet's own appearance, including the switch made by `preferredColorScheme`.
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        if !isEnabled {
            content
        } else if colorScheme == .dark {
            content
                .presentationBackground(.black)
        } else if #available(macOS 26.0, *) {
            content
                .background { Color.clear.glassEffect(.regular, in: .rect(cornerRadius: 20)) }
                .presentationBackground(.clear)
        } else {
            content
                .presentationBackground(.regularMaterial)
        }
    }
}

/// Shared copy/save actions, used by the detail sheet and the grid's context menu.
enum IconExport {
    /// Copies the image (rasterized to PNG when possible) plus its URL to the general pasteboard.
    @MainActor
    static func copyToPasteboard(_ asset: IconAsset) async throws {
        let (data, _) = try await URLSession.shared.data(from: asset.url)
        let item = NSPasteboardItem()
        item.setData(rasterizedPNG(from: data) ?? data, forType: .png)
        item.setString(asset.url.absoluteString, forType: .string)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([item])
    }

    /// Copies an SF Symbol's name (e.g. "speaker.plus"), the way code refers to it.
    @MainActor
    static func copyName(_ name: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(name, forType: .string)
    }

    @MainActor
    static func copyLink(_ asset: IconAsset) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(asset.url.absoluteString, forType: .string)
    }

    /// Downloads the asset and asks for a destination. Returns `false` when the user cancels.
    @MainActor
    static func save(_ asset: IconAsset, suggestedName: String) async throws -> Bool {
        let (data, _) = try await URLSession.shared.data(from: asset.url)
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        // Show "1337x.svg" instead of "1337x", so you can see which format you're saving.
        panel.isExtensionHidden = false
        if let type = UTType(filenameExtension: asset.format.rawValue) {
            panel.allowedContentTypes = [type]
        }
        let response = await presentSavePanel(panel)
        guard response == .OK, let destination = panel.url else { return false }
        try data.write(to: destination)
        return true
    }

    private static func rasterizedPNG(from data: Data) -> Data? {
        guard let image = NSImage(data: data),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    @MainActor
    private static func presentSavePanel(_ panel: NSSavePanel) async -> NSApplication.ModalResponse {
        await withCheckedContinuation { continuation in
            panel.begin { response in
                continuation.resume(returning: response)
            }
        }
    }
}

private struct VariantThumbnail: View {
    let url: URL?
    let label: String
    /// Measured brightness of the image; `nil` until it has loaded (or when it has its own background).
    let tone: IconTone?
    let isSelected: Bool
    let onLoad: (NSImage) -> Void
    let action: () -> Void

    // Black/white on purpose: the thumbnail shows the icon against maximum contrast.
    private var backgroundColor: Color {
        tone?.contrastingBackground ?? Color.gray.opacity(0.2)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                RemoteImage(url: url, onLoad: onLoad) {
                    ProgressView()
                }
                .padding(6)
                .frame(width: 44, height: 44)
                .background(backgroundColor)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isSelected ? Color.accentColor : .clear, lineWidth: 2)
                )

                // Weight change as well as colour, so selection isn't conveyed by colour alone.
                Text(IconEntry.variantDisplayName(label))
                    .font(.caption2)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(
            "Variant \(String(localized: IconEntry.variantDisplayName(label)))",
            comment: "Accessibility label of a variant thumbnail. The variable is the variant name (Standard, Light or Dark)."
        ))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview {
    IconDetailView(icon: IconEntry(
        id: "native:tracearr",
        name: "tracearr",
        title: "Tracearr",
        source: .native,
        aliases: [],
        categories: ["Media"],
        assets: [
            IconAsset(label: "Light", format: .png, url: URL(string: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/tracearr-light.png")!),
            IconAsset(label: "Dark", format: .png, url: URL(string: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/png/tracearr-dark.png")!)
        ]
    ), systemColorScheme: .light)
}

/// The nine SF Symbol weights, for the detail sheet's preview.
enum SymbolWeight: String, CaseIterable, Identifiable, Codable {
    case ultraLight, thin, light, regular, medium, semibold, bold, heavy, black
    var id: String { rawValue }

    var fontWeight: Font.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }

    var label: Text {
        switch self {
        case .ultraLight: return Text("Ultralight", comment: "SF Symbol weight.")
        case .thin: return Text("Thin", comment: "SF Symbol weight.")
        case .light: return Text(String(localized: "sfsymbols.weight.light", defaultValue: "Light", comment: "SF Symbol weight (not the light variant of a logo)."))
        case .regular: return Text("Regular", comment: "SF Symbol weight.")
        case .medium: return Text("Medium", comment: "SF Symbol weight.")
        case .semibold: return Text("Semibold", comment: "SF Symbol weight.")
        case .bold: return Text("Bold", comment: "SF Symbol weight.")
        case .heavy: return Text("Heavy", comment: "SF Symbol weight.")
        case .black: return Text(String(localized: "sfsymbols.weight.black", defaultValue: "Black", comment: "SF Symbol weight (not the colour black)."))
        }
    }
}

/// A label with values as tags (platform versions, categories) that wrap onto more lines:
/// on the same line as the label ("Tags: [Communication]"), or below it for long lists
/// ("Available Since:" with the platforms underneath).
private struct SymbolInfoRow: View {
    let title: Text
    let items: [String]
    /// The tags on the line below the label instead of next to it.
    var stacked = false

    var body: some View {
        if stacked {
            VStack(alignment: .leading, spacing: 5) {
                label
                chips
            }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                label
                chips
            }
        }
    }

    private var label: some View {
        title
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize()
    }

    private var chips: some View {
        WrappingHStack(spacing: 6) {
            ForEach(items, id: \.self) { item in
                // Platform names, versions and category names are data here.
                Text(verbatim: item)
                    .font(.caption)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Apple's usage restriction for a symbol (e.g. only to refer to FaceTime), shown like a
/// system warning callout so it isn't missed before copying.
private struct UsageRestrictionCallout: View {
    let note: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .symbolRenderingMode(.multicolor)
                .font(.title3)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Usage Restricted", comment: "Header of Apple's usage restriction for an SF Symbol in the detail sheet.")
                    .font(.caption.weight(.semibold))
                // Apple's own wording from macOS, only available in English.
                Text(verbatim: note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.yellow.opacity(0.12), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.yellow.opacity(0.45), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
    }
}

/// Lays out its children left to right and wraps onto a new line when the row is full.
private struct WrappingHStack: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let usedWidth = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? usedWidth, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(subviews, width: bounds.width) {
            for (index, x) in zip(row.indices, row.xs) {
                subviews[index].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified)
            }
        }
    }

    private struct Row {
        var indices: [Int] = []
        var xs: [CGFloat] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
        var y: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            if !row.indices.isEmpty && row.width + spacing + size.width > width {
                rows.append(row)
                row = Row(y: row.y + row.height + spacing)
            }
            row.xs.append(row.indices.isEmpty ? 0 : row.width + spacing)
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
