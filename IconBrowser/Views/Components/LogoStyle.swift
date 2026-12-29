import SwiftUI

/// Which variant of a logo to show and use: chosen automatically for the appearance (the
/// standard logo, or the dark-mode one for dark logos in dark mode), or always a given one.
enum LogoVariantChoice: String, CaseIterable, Identifiable {
    case automatic, standard, light, dark, icon, wordmark
    var id: String { rawValue }

    /// The variant key in `IconEntry.variantLabels`; `nil` for automatic.
    var variantKey: String? {
        switch self {
        case .automatic: return nil
        case .standard: return "Standard"
        case .light: return "Light"
        case .dark: return "Dark"
        case .icon: return "Icon"
        case .wordmark: return "Wordmark"
        }
    }

    var label: Text {
        switch self {
        case .automatic:
            return Text("Automatic", comment: "Logo variant choice: standard, or the dark-mode variant for dark icons in dark mode.")
        default:
            return Text(IconEntry.variantDisplayName(variantKey ?? "Standard"))
        }
    }

    /// Sources for which this variant choice is relevant. Used to filter available options.
    var relevantSources: [IconSource]? {
        switch self {
        case .automatic:
            return nil // Available for all sources
        case .standard:
            return [.native, .selfhst, .lobehub, .simpleIcons, .sfSymbols]
        case .light, .dark:
            return [.native, .selfhst, .lobehub]
        case .icon, .wordmark:
            return [.devicons]
        }
    }
}

/// How logos are shown and copied: variant and file format, set in Settings → Rendering.
struct LogoPreviewStyle: Equatable {
    var variant: LogoVariantChoice = .automatic
    var format: IconFormat = .svg

    static let standard = LogoPreviewStyle()
}

extension EnvironmentValues {
    /// The logo style from Settings, passed to grids, Home and the quick search panel.
    @Entry var logoPreviewStyle = LogoPreviewStyle.standard
}

extension IconEntry {
    /// The variant to show for a style; falls back to the automatic choice when the icon
    /// doesn't have the chosen variant (e.g. Simple Icons have no Light/Dark versions).
    func variantLabel(for choice: LogoVariantChoice, darkMode: Bool, standardTone: IconTone?) -> String {
        if let key = choice.variantKey, variantLabels.contains(key) { return key }
        return defaultVariantLabel(darkMode: darkMode, standardTone: standardTone)
    }

    /// The file to copy or save for a style: the chosen variant in the chosen format, or the
    /// closest available format.
    func asset(for style: LogoPreviewStyle, darkMode: Bool, standardTone: IconTone?) -> IconAsset? {
        asset(label: variantLabel(for: style.variant, darkMode: darkMode, standardTone: standardTone), preferring: style.format)
    }
}

/// Variant and format rows in the system's grouped style. Used inside a `Form`.
struct LogoStyleSection<Header: View>: View {
    @Binding var style: LogoPreviewStyle
    @ViewBuilder var header: Header

    var body: some View {
        Section {
            Picker(selection: $style.variant) {
                ForEach(LogoVariantChoice.allCases) { choice in
                    choice.label.tag(choice)
                }
            } label: {
                Label {
                    Text("Variant", comment: "Detail sheet of a logo: label of the Standard/Light/Dark variant choice.")
                } icon: {
                    Image(systemName: "circle.lefthalf.filled")
                }
            }
            .help(Text("Light and Dark mean different things per source; icons without that variant show their standard version.", comment: "Tooltip of the logo variant setting."))

            Picker(selection: $style.format) {
                ForEach(IconFormat.allCases) { format in
                    Text(verbatim: format.rawValue.uppercased()).tag(format)
                }
            } label: {
                Label {
                    Text("Format", comment: "Label of the picker that chooses the file format (SVG, PNG, WebP).")
                } icon: {
                    Image(systemName: "doc")
                }
            }
            .help(Text("Used for Copy and Save As; icons without this format use the closest one.", comment: "Tooltip of the logo format setting."))
        } header: {
            header
        }
    }
}

extension LogoStyleSection where Header == EmptyView {
    init(style: Binding<LogoPreviewStyle>) {
        self._style = style
        self.header = EmptyView()
    }
}
