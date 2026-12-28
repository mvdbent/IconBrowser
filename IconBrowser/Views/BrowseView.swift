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
                ScrollView {
                    LazyVGrid(columns: IconTileSize.columns(for: iconSize), spacing: 16) {
                        ForEach(icons) { icon in
                            IconButton(
                                icon: icon,
                                onOpen: { onOpen(icon) },
                                onStatus: { statusMessage = $0 }
                            )
                        }
                    }
                    .padding()
                    .environment(\.iconTileSize, iconSize)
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
}
