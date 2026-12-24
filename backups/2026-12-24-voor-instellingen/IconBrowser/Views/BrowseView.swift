import SwiftUI

/// The icon grid for "All Icons", a source or a category.
struct BrowseView: View {
    /// Icons to show, already filtered by scope and search query.
    let icons: [IconEntry]
    let query: String
    let hasSourceErrors: Bool
    let onOpen: (IconEntry) -> Void

    @State private var statusMessage: String?

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 120), spacing: 16)]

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
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(icons) { icon in
                            IconButton(
                                icon: icon,
                                onOpen: { onOpen(icon) },
                                onStatus: { statusMessage = $0 }
                            )
                        }
                    }
                    .padding()
                }
            }
            Divider()
            footer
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
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(8)
    }
}
