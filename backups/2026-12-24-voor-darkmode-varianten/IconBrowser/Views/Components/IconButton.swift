import SwiftUI

/// A grid tile that opens the detail sheet, with copy and save actions in its context menu.
struct IconButton: View {
    let icon: IconEntry
    let onOpen: () -> Void
    /// Receives a short confirmation or error message after a context-menu action.
    let onStatus: (String) -> Void

    var body: some View {
        // A real Button (instead of a tap gesture) gives keyboard focus,
        // press feedback and the button trait for VoiceOver.
        Button(action: onOpen) {
            IconTile(icon: icon)
        }
        .buttonStyle(.plain)
        // Icon and source names are data, not translatable text.
        .accessibilityLabel(Text(verbatim: "\(icon.title), \(icon.source.label)"))
        .accessibilityHint(Text("Shows details", comment: "Accessibility hint for an icon tile: activating it opens the detail sheet."))
        .contextMenu {
            Button(action: onOpen) {
                Text("Show Details", comment: "Context menu item that opens the detail sheet of an icon.")
            }
            if let asset = defaultAsset {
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
    }

    private var defaultAsset: IconAsset? {
        icon.preferredAsset(label: icon.defaultVariantLabel)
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
}

private struct IconTile: View {
    let icon: IconEntry

    var body: some View {
        VStack(spacing: 6) {
            RemoteImage(url: icon.thumbnailURL) {
                RoundedRectangle(cornerRadius: 8)
                    .fill(.quaternary)
            }
            .frame(width: 48, height: 48)

            Text(icon.title)
                .font(.caption2)
                .lineLimit(1)
                .truncationMode(.middle)

            Text(icon.source.label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 96)
        .padding(8)
        .contentShape(Rectangle())
    }
}
