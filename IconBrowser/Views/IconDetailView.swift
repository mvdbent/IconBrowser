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
    @State private var isBusy = false
    /// Measured brightness per image URL, filled in as the preview and variant thumbnails load.
    @State private var tones: [URL: IconTone] = [:]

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
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(
                "Preview of \(icon.title), variant \(String(localized: IconEntry.variantDisplayName(activeLabel)))",
                comment: "Accessibility label of the large icon preview. The first variable is the icon name, the second the variant name (Standard, Light or Dark)."
            ))
            .accessibilityAddTraits(.isImage)

            if icon.variantLabels.count > 1 {
                VStack(spacing: 6) {
                    Text("Variants", comment: "Header above the light/dark/standard variant thumbnails of an icon.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    HStack(spacing: 12) {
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
                }
            }

            if !icon.categories.isEmpty {
                Text(icon.categories.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if availableFormats.count > 1 {
                Picker(selection: Binding(
                    get: { activeFormat },
                    set: { selectedFormat = $0 }
                )) {
                    ForEach(availableFormats) { format in
                        Text(format.rawValue.uppercased()).tag(format)
                    }
                } label: {
                    Text("Format", comment: "Label of the picker that chooses the file format (SVG, PNG, WebP).")
                }
                .pickerStyle(.segmented)
                .frame(width: 220)
            }

            HStack(spacing: 12) {
                Button {
                    Task { await copyToClipboard() }
                } label: {
                    Label {
                        Text("Copy", comment: "Button that copies the icon image and its link.")
                    } icon: {
                        Image(systemName: "doc.on.doc")
                    }
                }
                .keyboardShortcut("c", modifiers: .command)
                .disabled(isBusy)

                Button {
                    Task { await saveAs() }
                } label: {
                    Label {
                        Text("Save As…", comment: "Menu item and button that saves the icon to a file.")
                    } icon: {
                        Image(systemName: "square.and.arrow.down")
                    }
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(isBusy || icon.asset(label: activeLabel, format: activeFormat) == nil)
            }

            if let statusMessage {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(24)
        .frame(width: 320)
        .modifier(GlassSheetBackground(isEnabled: usesGlassBackground))
        // For a Light/Dark variant, switch the sheet to the appearance that contrasts with
        // the icon, so you can judge it against a real background.
        .preferredColorScheme(previewColorScheme)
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

    @MainActor
    private func copyToClipboard() async {
        isBusy = true
        defer { isBusy = false }
        guard let asset = icon.preferredAsset(label: activeLabel) else {
            statusMessage = String(localized: "No image available", comment: "Error when the selected icon variant has no image to copy.")
            return
        }
        do {
            try await IconExport.copyToPasteboard(asset)
            statusMessage = String(localized: "Image and link copied", comment: "Confirmation after copying an icon image together with its link.")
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
