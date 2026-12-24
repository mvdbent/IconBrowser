import SwiftUI

extension IconSource {
    /// The logo of the collection, stored as a template image in the asset catalog so it
    /// takes on the foreground style (the accent colour) just like an SF Symbol does.
    var logo: ImageResource {
        switch self {
        case .native: return .sourceDashboardIcons
        case .selfhst: return .sourceSelfhst
        case .lobehub: return .sourceLobeHub
        case .simpleIcons: return .sourceSimpleIcons
        }
    }
}

/// The logo of an icon source, scaled to a square of `size` points.
///
/// The SVGs have very different native sizes (24 to 512 points), so unlike an SF Symbol
/// they don't follow the font size and need an explicit frame.
struct SourceLogo: View {
    let source: IconSource
    var size: CGFloat = 16

    var body: some View {
        Image(source.logo)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
