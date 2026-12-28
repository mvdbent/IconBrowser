import SwiftUI

/// How an SF Symbol is drawn in the detail sheet's preview.
enum SymbolPreviewMode: String, CaseIterable, Identifiable, Codable {
    case monochrome, hierarchical, palette, multicolor
    var id: String { rawValue }

    var label: Text {
        switch self {
        case .monochrome: return Text("Monochrome", comment: "SF Symbol rendering mode: one colour.")
        case .hierarchical: return Text("Hierarchical", comment: "SF Symbol rendering mode: one colour in several opacities.")
        case .palette: return Text("Palette", comment: "SF Symbol rendering mode: two or three chosen colours.")
        case .multicolor: return Text("Multicolor", comment: "SF Symbol rendering mode: the symbol's own colours.")
        }
    }
}

/// An SF Symbol from the SF Symbols source, drawn by the system. Tiles and result rows use the
/// defaults (monochrome in the text colour, so it follows light and dark mode); the detail
/// sheet's preview passes a rendering mode, weight and colours.
struct SystemSymbolImage: View {
    let name: String
    var mode: SymbolPreviewMode = .monochrome
    var weight: Font.Weight = .regular
    /// Monochrome/hierarchical colour and the first palette colour; `nil` is the text colour.
    var primaryColor: Color? = nil
    /// Second palette colour and the tintable parts of multicolour symbols.
    var accentColor: Color? = nil

    init(name: String, mode: SymbolPreviewMode = .monochrome, weight: Font.Weight = .regular,
         primaryColor: Color? = nil, accentColor: Color? = nil) {
        self.name = name
        self.mode = mode
        self.weight = weight
        self.primaryColor = primaryColor
        self.accentColor = accentColor
    }

    /// Draws the symbol in a preview style (toolbar button or detail sheet).
    init(name: String, style: SymbolPreviewStyle) {
        self.init(
            name: name,
            mode: style.mode,
            weight: style.weight.fontWeight,
            primaryColor: style.primary.color,
            accentColor: style.accent.color
        )
    }

    var body: some View {
        // Sized with a font instead of `resizable()`, which would lose the weight: the point
        // size follows the available square (symbols are a bit wider than tall at this size).
        GeometryReader { proxy in
            Image(systemName: name)
                .font(.system(size: min(proxy.size.width, proxy.size.height) * 0.7, weight: weight))
                .modifier(SymbolRendering(mode: mode, primary: primaryColor ?? .primary, accent: accentColor ?? .accentColor))
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .accessibilityHidden(true)
    }
}

struct SymbolRendering: ViewModifier {
    let mode: SymbolPreviewMode
    let primary: Color
    let accent: Color

    func body(content: Content) -> some View {
        switch mode {
        case .monochrome:
            content.symbolRenderingMode(.monochrome).foregroundStyle(primary)
        case .hierarchical:
            content.symbolRenderingMode(.hierarchical).foregroundStyle(primary)
        case .palette:
            content.symbolRenderingMode(.palette).foregroundStyle(primary, accent, .gray)
        case .multicolor:
            // Fixed colours stay; the parts Apple marks as tintable follow the accent colour.
            content.symbolRenderingMode(.multicolor).foregroundStyle(accent)
        }
    }
}
