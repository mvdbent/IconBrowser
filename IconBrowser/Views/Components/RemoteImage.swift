import SwiftUI
import AppKit

struct RemoteImage<Placeholder: View>: View {
    let url: URL?
    /// Called with the decoded image once it has loaded, e.g. to analyze its brightness.
    let onLoad: ((NSImage) -> Void)?
    /// Draw only the image's shape, in the current foreground style (for single-colour logos).
    let isTemplate: Bool
    let placeholder: () -> Placeholder

    @State private var nsImage: NSImage?
    @State private var failed = false

    init(
        url: URL?,
        isTemplate: Bool = false,
        onLoad: ((NSImage) -> Void)? = nil,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.url = url
        self.isTemplate = isTemplate
        self.onLoad = onLoad
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let nsImage {
                Image(nsImage: nsImage)
                    .renderingMode(isTemplate ? .template : .original)
                    .resizable()
                    .scaledToFit()
            } else if failed {
                // Show a clear failure state instead of leaving a spinner running forever.
                Image(systemName: "exclamationmark.triangle")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(Text("Image couldn’t be loaded", comment: "Accessibility label of the warning shown when an icon image fails to load."))
            } else {
                placeholder()
            }
        }
        .task(id: url) {
            nsImage = nil
            failed = false
            guard let url else {
                failed = true
                return
            }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                if let image = NSImage(data: data) {
                    nsImage = image
                    onLoad?(image)
                } else {
                    failed = true
                }
            } catch {
                failed = true
            }
        }
    }
}
