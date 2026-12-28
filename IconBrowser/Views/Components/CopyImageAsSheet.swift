import SwiftUI

/// "Copy Image As…" for an SF Symbol, like the SF Symbols app: format, point size, pixel scale
/// (PNG only) and symbol scale. The choices are kept, so "Copy Image" uses them afterwards.
struct CopyImageAsSheet: View {
    let symbolName: String
    let style: SymbolPreviewStyle
    /// Called after copying, with a confirmation or error message.
    let onFinish: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var settings = SymbolCopySettings.saved

    var body: some View {
        VStack(alignment: .trailing, spacing: 20) {
            // The classic two-column dialog layout: right-aligned labels, controls on the left.
            Form {
                Picker(selection: $settings.format) {
                    ForEach(SymbolImageFormat.allCases) { format in
                        Text(verbatim: format.label).tag(format)
                    }
                } label: {
                    Text("Copy As:", comment: "Label of the file format picker in Copy Image As.")
                }
                .fixedSize()

                TextField(value: $settings.pointSize, format: .number.precision(.fractionLength(0...1))) {
                    Text("Point Size:", comment: "Label of the point size field in Copy Image As.")
                }

                TextField(value: $settings.pixelScale, format: .number.precision(.fractionLength(0...1))) {
                    Text("Pixel Scale:", comment: "Label of the pixel scale field in Copy Image As (1 = 1 pixel per point, 2 = Retina).")
                }
                // SVG is a vector format: it has no pixels.
                .disabled(settings.format == .svg)

                Picker(selection: $settings.symbolScale) {
                    ForEach(SymbolImageScale.allCases) { scale in
                        scale.label.tag(scale)
                    }
                } label: {
                    Text("Symbol Scale:", comment: "Label of the symbol scale picker in Copy Image As.")
                }
                .fixedSize()
            }
            .formStyle(.columns)

            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Text("Cancel", comment: "Button that closes Copy Image As without copying.")
                }
                .keyboardShortcut(.cancelAction)

                Button {
                    copy()
                } label: {
                    Text("Copy Image", comment: "Button and menu item that copies an SF Symbol as an image (PNG or SVG).")
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(24)
        .frame(width: 340)
    }

    private func copy() {
        settings.pointSize = min(max(settings.pointSize, 1), 2000)
        settings.pixelScale = min(max(settings.pixelScale, 1), 8)
        settings.save()
        let copied = SymbolExport.copyImage(name: symbolName, style: style, settings: settings)
        onFinish(copied
            ? String(localized: "Image copied as \(settings.format.label)", comment: "Confirmation after copying an SF Symbol as an image. The variable is PNG or SVG.")
            : String(localized: "Couldn’t copy the image", comment: "Error when an SF Symbol couldn't be rendered for copying."))
        dismiss()
    }
}
