import AppKit
import SwiftUI

/// A colour for the SF Symbol preview, chosen like in Apple's SF Symbols app: a named system
/// colour, a semantic (label) colour, the accent colour, or a custom colour.
enum SymbolColorChoice: String, CaseIterable, Identifiable, Codable {
    case none, red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown
    case white, gray, black
    case primary, secondary, tertiary, quaternary
    case accent, custom

    var id: String { rawValue }

    /// The system colour, so it adapts to light/dark mode like in the SF Symbols app.
    /// `nil` for `.custom` (that one comes from the colour well) and clear for `.none`.
    var nsColor: NSColor? {
        switch self {
        case .none: return .clear
        case .red: return .systemRed
        case .orange: return .systemOrange
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .mint: return .systemMint
        case .teal: return .systemTeal
        case .cyan: return .systemCyan
        case .blue: return .systemBlue
        case .indigo: return .systemIndigo
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .brown: return .systemBrown
        case .white: return .white
        case .gray: return .systemGray
        case .black: return .black
        case .primary: return .labelColor
        case .secondary: return .secondaryLabelColor
        case .tertiary: return .tertiaryLabelColor
        case .quaternary: return .quaternaryLabelColor
        case .accent: return .controlAccentColor
        case .custom: return nil
        }
    }

    var name: Text {
        switch self {
        case .none: return Text("None", comment: "SF Symbol preview colour: no colour (invisible).")
        case .red: return Text("Red", comment: "SF Symbol preview colour.")
        case .orange: return Text("Orange", comment: "SF Symbol preview colour.")
        case .yellow: return Text("Yellow", comment: "SF Symbol preview colour.")
        case .green: return Text("Green", comment: "SF Symbol preview colour.")
        case .mint: return Text("Mint", comment: "SF Symbol preview colour.")
        case .teal: return Text("Teal", comment: "SF Symbol preview colour.")
        case .cyan: return Text("Cyan", comment: "SF Symbol preview colour.")
        case .blue: return Text("Blue", comment: "SF Symbol preview colour.")
        case .indigo: return Text("Indigo", comment: "SF Symbol preview colour.")
        case .purple: return Text("Purple", comment: "SF Symbol preview colour.")
        case .pink: return Text("Pink", comment: "SF Symbol preview colour.")
        case .brown: return Text("Brown", comment: "SF Symbol preview colour.")
        case .white: return Text("White", comment: "SF Symbol preview colour.")
        case .gray: return Text("Gray", comment: "SF Symbol preview colour.")
        case .black: return Text("Black", comment: "SF Symbol preview colour.")
        case .primary: return Text("Primary", comment: "Label of the primary colour picker for the SF Symbol preview in the detail sheet.")
        case .secondary: return Text("Secondary", comment: "SF Symbol preview colour: the secondary label colour.")
        case .tertiary: return Text("Tertiary", comment: "SF Symbol preview colour: the tertiary label colour.")
        case .quaternary: return Text("Quaternary", comment: "SF Symbol preview colour: the quaternary label colour.")
        case .accent: return Text("Accent", comment: "Label of the accent colour picker for the SF Symbol preview in the detail sheet.")
        case .custom: return Text("Custom", comment: "SF Symbol preview colour: pick any colour with the colour picker.")
        }
    }

    /// A small coloured dot for the menu. Drawn as a bitmap so the menu keeps its colour
    /// (menu item symbols would be shown as templates in the text colour).
    func dot(custom: Color) -> NSImage {
        let fill = nsColor ?? NSColor(custom)
        let size = NSSize(width: 12, height: 12)
        return NSImage(size: size, flipped: false) { rect in
            let circle = NSBezierPath(ovalIn: rect.insetBy(dx: 0.5, dy: 0.5))
            (self == .none ? NSColor.white : fill).setFill()
            circle.fill()
            // White and "None" would disappear against the menu: give them an outline.
            if self == .none || self == .white || self == .quaternary {
                NSColor.separatorColor.setStroke()
                circle.lineWidth = 1
                circle.stroke()
            }
            return true
        }
    }
}

/// The colour a choice stands for, including the opacity.
struct SymbolColor: Equatable, Codable {
    var choice: SymbolColorChoice
    var custom: Color = .pink
    var opacity: Double = 1

    init(choice: SymbolColorChoice, custom: Color = .pink, opacity: Double = 1) {
        self.choice = choice
        self.custom = custom
        self.opacity = opacity
    }

    // Saved in the preferences; the custom colour as sRGB components.
    private enum CodingKeys: String, CodingKey { case choice, custom, opacity }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        choice = (try? container.decode(SymbolColorChoice.self, forKey: .choice)) ?? .primary
        opacity = (try? container.decode(Double.self, forKey: .opacity)) ?? 1
        if let rgba = try? container.decode([Double].self, forKey: .custom), rgba.count == 4 {
            custom = Color(.sRGB, red: rgba[0], green: rgba[1], blue: rgba[2], opacity: rgba[3])
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(choice, forKey: .choice)
        try container.encode(opacity, forKey: .opacity)
        let color = NSColor(custom).usingColorSpace(.sRGB) ?? .systemPink
        try container.encode(
            [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent].map(Double.init),
            forKey: .custom
        )
    }

    var color: Color {
        let base = choice.nsColor.map { Color(nsColor: $0) } ?? custom
        return base.opacity(opacity)
    }
}

/// One row like in the SF Symbols app: the name on the left; on the right a borderless colour
/// menu and the opacity, or a colour well instead of the opacity when Custom is chosen.
/// Meant for a grouped `Form`, where it gets the system's row look.
struct SymbolColorControl: View {
    let label: Text
    @Binding var value: SymbolColor

    var body: some View {
        LabeledContent {
            HStack(spacing: 10) {
                Picker(selection: $value.choice) {
                    ForEach(SymbolColorChoice.allCases) { choice in
                        Label {
                            choice.name
                        } icon: {
                            Image(nsImage: choice.dot(custom: value.custom))
                        }
                        .tag(choice)
                    }
                } label: {
                    label
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()

                if value.choice == .custom {
                    // The colour well takes the opacity field's place; it has its own opacity.
                    ColorPicker(selection: $value.custom, supportsOpacity: true) {
                        label
                    }
                    .labelsHidden()
                    .frame(width: 64)
                } else {
                    OpacityField(opacity: $value.opacity)
                }
            }
        } label: {
            label
        }
    }
}

/// "100%" in a rounded grey field, like the SF Symbols app.
private struct OpacityField: View {
    @Binding var opacity: Double
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(value: $opacity, format: .percent.precision(.fractionLength(0))) {
            Text("Opacity", comment: "Accessibility label of the opacity field of an SF Symbol preview colour.")
        }
        .labelsHidden()
        .textFieldStyle(.plain)
        .multilineTextAlignment(.center)
        .monospacedDigit()
        .frame(width: 52)
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .focused($isFocused)
        .onChange(of: opacity) { _, newValue in
            // Keep it between 0 and 100 %.
            let clamped = min(max(newValue, 0), 1)
            if clamped != newValue { opacity = clamped }
        }
        .help(Text("Opacity", comment: "Accessibility label of the opacity field of an SF Symbol preview colour."))
    }
}

// MARK: - Shared preview style

/// How SF Symbols are drawn in the preview: rendering mode, weight and the two colours.
/// Set for the whole grid with the toolbar's paint palette button, and per symbol in the
/// detail sheet (which starts from the grid's style).
struct SymbolPreviewStyle: Equatable, Codable {
    var mode: SymbolPreviewMode = .monochrome
    var weight: SymbolWeight = .regular
    var primary = SymbolColor(choice: .primary)
    var accent = SymbolColor(choice: .accent)

    /// Apple's defaults: monochrome, regular, primary and accent colour.
    static let standard = SymbolPreviewStyle()
}

/// Lets `@AppStorage` keep the default style (Settings → SF Symbols) as JSON.
extension SymbolPreviewStyle: RawRepresentable {
    init?(rawValue: String) {
        guard let data = rawValue.data(using: .utf8),
              let style = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = style
    }

    var rawValue: String {
        // Encode a copy of the fields, not `self`, so Codable doesn't recurse into `rawValue`.
        let fields = Fields(mode: mode, weight: weight, primary: primary, accent: accent)
        guard let data = try? JSONEncoder().encode(fields) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private struct Fields: Codable {
        let mode: SymbolPreviewMode
        let weight: SymbolWeight
        let primary: SymbolColor
        let accent: SymbolColor
    }

    private enum CodingKeys: String, CodingKey { case mode, weight, primary, accent }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? container.decode(SymbolPreviewMode.self, forKey: .mode)) ?? .monochrome
        weight = (try? container.decode(SymbolWeight.self, forKey: .weight)) ?? .regular
        primary = (try? container.decode(SymbolColor.self, forKey: .primary)) ?? SymbolColor(choice: .primary)
        accent = (try? container.decode(SymbolColor.self, forKey: .accent)) ?? SymbolColor(choice: .accent)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(mode, forKey: .mode)
        try container.encode(weight, forKey: .weight)
        try container.encode(primary, forKey: .primary)
        try container.encode(accent, forKey: .accent)
    }
}

extension EnvironmentValues {
    /// The grid's SF Symbols style; `nil` outside the SF Symbols overviews (plain monochrome).
    @Entry var symbolPreviewStyle: SymbolPreviewStyle? = nil
}

/// Rendering mode, weight and colours in the system's grouped style, like the SF Symbols
/// app's inspector. Used in the detail sheet and in the toolbar's popover.
struct SymbolStyleForm: View {
    @Binding var style: SymbolPreviewStyle
    /// Whether Multicolor can be picked (the detail sheet only allows it for symbols that
    /// have their own colours; for the grid it applies to those that do).
    var allowsMulticolor = true

    var body: some View {
        Form {
            SymbolStyleSections(style: $style, allowsMulticolor: allowsMulticolor)
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .scrollContentBackground(.hidden)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The SF Symbols style rows as two sections (rendering and weight; colours), for use inside
/// a `Form`. The optional header goes above the first section (Settings → Rendering).
struct SymbolStyleSections<Header: View>: View {
    @Binding var style: SymbolPreviewStyle
    var allowsMulticolor = true
    @ViewBuilder var header: Header

    var body: some View {
        Section {
            Picker(selection: $style.mode) {
                ForEach(SymbolPreviewMode.allCases) { mode in
                    mode.label.tag(mode)
                        .selectionDisabled(mode == .multicolor && !allowsMulticolor)
                }
            } label: {
                Label {
                    Text("Rendering", comment: "Label of the SF Symbol rendering mode picker in the detail sheet.")
                } icon: {
                    Image(systemName: "paintpalette")
                }
            }

            Picker(selection: $style.weight) {
                ForEach(SymbolWeight.allCases) { weight in
                    weight.label.tag(weight)
                }
            } label: {
                Label {
                    Text("Weight", comment: "Label of the SF Symbol weight picker in the detail sheet.")
                } icon: {
                    Image(systemName: "bold")
                }
            }
        } header: {
            header
        }

        Section {
            SymbolColorControl(
                label: Text("Primary", comment: "Label of the primary colour picker for the SF Symbol preview in the detail sheet."),
                value: $style.primary
            )
            .help(Text("The symbol’s colour in Monochrome and Hierarchical, and the first colour in Palette.", comment: "Tooltip of the primary colour picker for the SF Symbol preview."))

            SymbolColorControl(
                label: Text("Accent", comment: "Label of the accent colour picker for the SF Symbol preview in the detail sheet."),
                value: $style.accent
            )
            .help(Text("The second colour in Palette, and the parts of a Multicolor symbol that follow the accent colour.", comment: "Tooltip of the accent colour picker for the SF Symbol preview."))
        }
    }
}

extension SymbolStyleSections where Header == EmptyView {
    init(style: Binding<SymbolPreviewStyle>, allowsMulticolor: Bool = true) {
        self._style = style
        self.allowsMulticolor = allowsMulticolor
        self.header = EmptyView()
    }
}
