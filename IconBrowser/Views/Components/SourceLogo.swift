import SwiftUI

extension IconSource {
    /// The logo of the collection, stored as a template image in the asset catalog so it
    /// takes on the foreground style (the accent colour) just like an SF Symbol does.
    /// `nil` for SF Symbols, which use `logoSymbolName` instead.
    var logo: ImageResource? {
        switch self {
        case .native: return .sourceDashboardIcons
        case .selfhst: return .sourceSelfhst
        case .lobehub: return .sourceLobeHub
        case .simpleIcons: return .sourceSimpleIcons
        case .devicons: return .sourceDevicons
        case .appCatalog: return .sourceAppCatalog
        case .sfSymbols: return nil
        }
    }

    /// SF Symbols is represented by a symbol (Apple's SF Symbols logo isn't available to apps).
    var logoSymbolName: String { "star.square.on.square" }
}

/// The logo of an icon source, scaled to a square of `size` points.
///
/// The SVGs have very different native sizes (24 to 512 points), so unlike an SF Symbol
/// they don't follow the font size and need an explicit frame.
struct SourceLogo: View {
    let source: IconSource
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let logo = source.logo {
                Image(logo)
                    .renderingMode(.template)
                    .resizable()
            } else {
                Image(systemName: source.logoSymbolName)
                    .resizable()
            }
        }
        .scaledToFit()
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
