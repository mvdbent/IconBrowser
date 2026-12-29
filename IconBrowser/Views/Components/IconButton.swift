import SwiftUI

/// A grid tile that opens the detail sheet, with copy and save actions in its context menu.
struct IconButton: View {
    let icon: IconEntry
    var isSelected: Bool = false
    let onSelect: (() -> Void)?
    let onOpen: () -> Void
    /// Receives a short confirmation or error message after a context-menu action.
    let onStatus: (String) -> Void

    @Environment(\.colorScheme) private var colorScheme
    /// The style the tile shows SF Symbols in; Copy Image copies what you see.
    @Environment(\.symbolPreviewStyle) private var symbolStyle
    /// Variant and format for logos (Settings → Rendering).
    @Environment(\.logoPreviewStyle) private var logoStyle
    @State private var isCopyImageAsPresented = false

    var body: some View {
        IconTile(icon: icon, isSelected: isSelected)
            .modifier(TileGestureHandler(
                onSingleTap: {
                    onSelect?()
                    onOpen()
                },
                onDoubleTap: performCopyAction
            ))
            .onHover { isHovering in
                if isHovering {
                    onSelect?()
                }
            }
            // Icon and source names are data, not translatable text.
            .accessibilityLabel(Text(verbatim: "\(icon.title), \(icon.source.label)"))
            .accessibilityHint(Text("Double-click to copy, single-click for details", comment: "Accessibility hint for icon tiles: double-click copies, single-click shows details."))
            .contextMenu {
            Button(action: onOpen) {
                Text("Show Details", comment: "Context menu item that opens the detail sheet of an icon.")
            }
            if icon.isSystemSymbol {
                Divider()
                Button {
                    let format = SymbolExport.copyNameAndImage(name: icon.name, style: symbolStyle ?? .standard)
                    onStatus(String(localized: "Name and image copied as \(format.label)", comment: "Confirmation after Copy Name of an SF Symbol: its name as text and the symbol as an image. The variable is PNG or SVG."))
                } label: {
                    Text("Copy Name", comment: "Menu item and button that copies an SF Symbol's name, e.g. speaker.plus.")
                }
                Button {
                    copySymbolImage()
                } label: {
                    Text("Copy Image", comment: "Button and menu item that copies an SF Symbol as an image (PNG or SVG).")
                }
                Button {
                    isCopyImageAsPresented = true
                } label: {
                    Text("Copy Image As…", comment: "Menu item that opens the options for copying an SF Symbol as PNG or SVG.")
                }
                Button {
                    Task {
                        guard let result = await SymbolExport.save(name: icon.name, style: symbolStyle ?? .standard) else { return }
                        onStatus(result.saved
                            ? String(localized: "Saved as \(result.format.label)", comment: "Confirmation after saving an SF Symbol to a file. The variable is PNG or SVG.")
                            : String(localized: "Couldn’t save the image", comment: "Error when an SF Symbol couldn't be rendered or written to a file."))
                    }
                } label: {
                    Text("Save Image As…", comment: "Menu item that saves an SF Symbol to a PNG or SVG file.")
                }
            } else if let asset = defaultAsset {
                Divider()
                Button {
                    Task { await copyImage(asset) }
                } label: {
                    Text("Copy Image", comment: "Context menu item that copies the icon image and its link.")
                }
                Button {
                    IconExport.copyLink(asset)
                    onStatus(String(localized: "Link copied", comment: "Confirmation after copying an icon's link."))
                } label: {
                    Text("Copy Link", comment: "Context menu item that copies the icon's URL.")
                }
                Button {
                    Task { await save(asset) }
                } label: {
                    Text("Save As…", comment: "Menu item and button that saves the icon to a file.")
                }
            }
        }
        .sheet(isPresented: $isCopyImageAsPresented) {
            CopyImageAsSheet(symbolName: icon.name, style: symbolStyle ?? .standard, onFinish: onStatus)
        }
    }

    /// Copies the symbol in the format last chosen in Copy Image As (PNG by default).
    private func copySymbolImage() {
        let settings = SymbolCopySettings.saved
        let copied = SymbolExport.copyImage(name: icon.name, style: symbolStyle ?? .standard, settings: settings)
        onStatus(copied
            ? String(localized: "Image copied as \(settings.format.label)", comment: "Confirmation after copying an SF Symbol as an image. The variable is PNG or SVG.")
            : String(localized: "Couldn’t copy the image", comment: "Error when an SF Symbol couldn't be rendered for copying."))
    }

    /// The variant shown on the tile, in the chosen format, so Copy and Save give you what you see.
    private var defaultAsset: IconAsset? {
        let tone = icon.thumbnailURL.flatMap { IconToneCache.tones[$0] }
        return icon.asset(for: logoStyle, darkMode: colorScheme == .dark, standardTone: tone)
    }

    private func copyImage(_ asset: IconAsset) async {
        do {
            try await IconExport.copyToPasteboard(asset)
            onStatus(String(localized: "Image and link copied", comment: "Confirmation after copying an icon image together with its link."))
        } catch {
            onStatus(String(localized: "Copy failed: \(error.localizedDescription)", comment: "Error after copying an icon failed. The variable is the system error message."))
        }
    }

    private func save(_ asset: IconAsset) async {
        do {
            if try await IconExport.save(asset, suggestedName: "\(icon.name).\(asset.format.rawValue)") {
                onStatus(String(localized: "Saved", comment: "Confirmation after saving an icon to a file."))
            }
        } catch {
            onStatus(String(localized: "Save failed: \(error.localizedDescription)", comment: "Error after saving an icon failed. The variable is the system error message."))
        }
    }

    /// Performs the primary copy action when user double-clicks the tile.
    /// For SF Symbols: copies name + image (like "Copy Name").
    /// For logos: copies image + link (like "Copy Image").
    private func performCopyAction() {
        if icon.isSystemSymbol {
            let format = SymbolExport.copyNameAndImage(name: icon.name, style: symbolStyle ?? .standard)
            onStatus(String(localized: "Name and image copied (\(format.label))", comment: "Confirmation after double-clicking SF Symbol to copy name and image. The variable is PNG or SVG."))
        } else if let asset = defaultAsset {
            Task {
                do {
                    try await IconExport.copyToPasteboard(asset)
                    let format = asset.format.rawValue.uppercased()
                    onStatus(String(localized: "Image and link copied (\(format))", comment: "Confirmation after double-clicking icon to copy image and link. The variable is the format (SVG, PNG, or WEBP)."))
                } catch {
                    onStatus(String(localized: "Copy failed: \(error.localizedDescription)", comment: "Error after copying icon failed. The variable is the system error message."))
                }
            }
        }
    }
}

/// Handles both single-click (delayed to detect double-click) and double-click gestures.
/// Single-click opens detail sheet after 250ms if no second click arrives.
/// Double-click triggers immediate copy action.
private struct TileGestureHandler: ViewModifier {
    let onSingleTap: () -> Void
    let onDoubleTap: () -> Void

    @State private var tapCount = 0
    @State private var tapTimer: Timer?

    func body(content: Content) -> some View {
        content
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
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(.default) {
                // VoiceOver and keyboard: trigger copy action (the primary action)
                onDoubleTap()
            }
    }
}

/// The size of the icons in the grids, set with the slider in the overview's bottom bar (like
/// Finder's icon view). The raster thumbnails are 512–640 px, so they stay sharp on Retina up to
/// the maximum; SVG logos and SF Symbols are vectors.
enum IconTileSize {
    static let range: ClosedRange<Double> = 32...256
    static let step: Double = 8
    /// The size the grids had before the slider existed.
    static let standard: Double = 48

    /// Width of a tile: room for the label next to small icons, without making big tiles needlessly wide.
    static func tileWidth(for size: Double) -> Double {
        max(size + 48, 96)
    }

    /// Adaptive grid columns for tiles of this size.
    static func columns(for size: Double) -> [GridItem] {
        let width = tileWidth(for: size)
        return [GridItem(.adaptive(minimum: width, maximum: width * 1.25), spacing: 16)]
    }
}

extension EnvironmentValues {
    /// The icon size of the grid tiles (points), from the overview's size slider.
    @Entry var iconTileSize: Double = IconTileSize.standard
}

private struct IconTile: View {
    let icon: IconEntry
    var isSelected: Bool = false
    @Environment(\.iconTileSize) private var size

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.logoPreviewStyle) private var logoStyle
    /// The SF Symbols overviews' style from the toolbar; `nil` elsewhere.
    @Environment(\.symbolPreviewStyle) private var symbolStyle
    /// Tone of the standard thumbnail once measured here; triggers the switch to the dark-mode variant.
    @State private var measuredTone: IconTone?

    private var isDark: Bool { colorScheme == .dark }

    private var standardTone: IconTone? {
        measuredTone ?? icon.thumbnailURL.flatMap { IconToneCache.tones[$0] }
    }

    /// An icon with a dark-mode variant first shows its standard version, which is measured;
    /// only if that turns out to be dark does the tile switch to the variant in dark mode.
    /// Measured in light mode too: the image isn't reloaded when the appearance changes,
    /// so a tile that loaded in light mode would otherwise never find out.
    private var needsMeasuring: Bool {
        // Only the automatic choice depends on the tone (and only then is the standard shown).
        logoStyle.variant == .automatic && icon.hasDarkModeVariant && standardTone == nil
    }

    var body: some View {
        VStack(spacing: 6) {
            Group {
                if icon.isSystemSymbol {
                    if let symbolStyle {
                        SystemSymbolImage(name: icon.name, style: symbolStyle)
                    } else {
                        SystemSymbolImage(name: icon.name)
                    }
                } else {
                    // In dark mode: the dark-mode variant for dark logos, and single-colour logos in the text colour.
                    RemoteImage(
                        url: icon.thumbnailURL(label: icon.variantLabel(for: logoStyle.variant, darkMode: isDark, standardTone: standardTone)),
                        isTemplate: isDark && icon.source.isMonochrome,
                        onLoad: needsMeasuring ? recordStandardTone : nil
                    ) {
                        RoundedRectangle(cornerRadius: size / 6)
                            .fill(.quaternary)
                    }
                }
            }
            .foregroundStyle(.primary)
            .frame(width: size, height: size)

            Text(icon.title)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)

            Text(icon.source.label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: IconTileSize.tileWidth(for: size))
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
        )
        .contentShape(Rectangle())
    }

    private func recordStandardTone(_ image: NSImage) {
        guard let url = icon.thumbnailURL, let tone = IconTone.analyze(image) else { return }
        IconToneCache.tones[url] = tone
        measuredTone = tone
    }
}
