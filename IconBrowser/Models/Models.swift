import Foundation
import SwiftUI

enum IconFormat: String, CaseIterable, Identifiable {
    case svg, png, webp
    var id: String { rawValue }
}

enum IconSource: String, CaseIterable, Identifiable {
    case native, selfhst, lobehub, simpleIcons, devicons, sfSymbols, appCatalog

    var id: String { rawValue }

    var label: String {
        switch self {
        case .native: return "Dashboard Icons"
        case .selfhst: return "selfh.st"
        case .lobehub: return "LobeHub"
        case .simpleIcons: return "Simple Icons"
        case .devicons: return "Devicons"
        case .sfSymbols: return "SF Symbols"
        case .appCatalog: return "AppCatalog"
        }
    }

    /// Brand names in `label` are not translated; this short description is.
    var summary: LocalizedStringResource {
        switch self {
        case .native: return LocalizedStringResource("The collection from dashboardicons.com", comment: "Description of the Dashboard Icons source on the start screen.")
        case .selfhst: return LocalizedStringResource("Icons for self-hosted apps", comment: "Description of the selfh.st icon source on the start screen.")
        case .lobehub: return LocalizedStringResource("Logos of AI services and models", comment: "Description of the LobeHub icon source on the start screen.")
        case .simpleIcons: return LocalizedStringResource("Brand icons as SVG", comment: "Description of the Simple Icons source on the start screen.")
        case .devicons: return LocalizedStringResource("Developer, brand, and technology icons", comment: "Description of the Devicons source on the start screen.")
        case .sfSymbols: return LocalizedStringResource("Symbols built into macOS", comment: "Description of the SF Symbols source on the start screen.")
        case .appCatalog: return LocalizedStringResource("macOS app icons from the community", comment: "Description of the AppCatalog source on the start screen.")
        }
    }

    /// The variant made for dark backgrounds, or `nil` when the source has none.
    ///
    /// The sources name it differently: Dashboard Icons and selfh.st call the white version
    /// "Light" (a light icon), while LobeHub keeps it in its `dark/` folder (for dark mode).
    /// Checked against GitHub, OpenAI, Claude and Ollama icons in December 2026.
    var darkModeVariantLabel: String? {
        switch self {
        case .native, .selfhst: return "Light"
        case .lobehub: return "Dark"
        case .simpleIcons, .devicons, .sfSymbols, .appCatalog: return nil
        }
    }

    /// Simple Icons are single-colour black SVGs; they're drawn in the text colour instead,
    /// so they stay visible in dark mode. Exports still use the original file.
    var isMonochrome: Bool {
        self == .simpleIcons
    }

    /// SF Symbols come from macOS itself: drawn with `Image(systemName:)` and copied by name,
    /// without files or links.
    var isSystemSymbols: Bool {
        self == .sfSymbols
    }

    /// The logo collections. SF Symbols are left out of "All Icons" and the category list so
    /// those stay about logos; they're still found when searching.
    var isLogoCollection: Bool {
        !isSystemSymbols
    }

    /// The public website of the collection, where people can browse it and read how to use it.
    var websiteURL: URL? {
        switch self {
        case .native: return URL(string: "https://dashboardicons.com")
        case .selfhst: return URL(string: "https://selfh.st/icons")
        case .lobehub: return URL(string: "https://lobehub.com/icons")
        case .simpleIcons: return URL(string: "https://simpleicons.org")
        case .devicons: return URL(string: "https://devicons.io")
        case .sfSymbols: return URL(string: "https://developer.apple.com/sf-symbols/")
        case .appCatalog: return URL(string: "https://appcatalog.cloud/apps")
        }
    }

    /// The GitHub repository of the collection (source files, license, contributions).
    var repositoryURL: URL? {
        switch self {
        case .native: return URL(string: "https://github.com/homarr-labs/dashboard-icons")
        case .selfhst: return URL(string: "https://github.com/selfhst/icons")
        case .lobehub: return URL(string: "https://github.com/lobehub/lobe-icons")
        case .simpleIcons: return URL(string: "https://github.com/simple-icons/simple-icons")
        case .devicons: return URL(string: "https://github.com/vorillaz/devicons")
        case .sfSymbols, .appCatalog: return nil
        }
    }

}

/// What the main window is showing: the start screen or a (filtered) set of icons.
enum BrowseScope: Hashable {
    case home
    case all
    case source(IconSource)
    case category(String)
    /// An SF Symbols category, e.g. "weather" (see `SFSymbolCategory`).
    case symbolCategory(String)
}

/// Filter for icons based on available variants.
enum VariantFilter: String, CaseIterable, Identifiable {
    case all = "All"
    case lightDark = "Light/Dark"
    case iconWordmark = "Icon/Wordmark"

    var id: String { rawValue }

    /// Localized label for the filter.
    var label: Text {
        switch self {
        case .all:
            return Text("Show All", comment: "Filter option to show all icons without filtering")
        case .lightDark:
            return Text("Light / Dark", comment: "Filter option for icons with Light or Dark variant")
        case .iconWordmark:
            return Text("Icon / Wordmark", comment: "Filter option for Devicons with Icon or Wordmark variant")
        }
    }

    /// Whether this filter applies to the given icon.
    func applies(to icon: IconEntry) -> Bool {
        switch self {
        case .all:
            return true
        case .lightDark:
            return icon.variantLabels.contains("Light") || icon.variantLabels.contains("Dark")
        case .iconWordmark:
            return icon.variantLabels.contains("Icon") || icon.variantLabels.contains("Wordmark")
        }
    }

    /// Sources for which this filter is relevant. `nil` means relevant for all sources.
    var relevantSources: [IconSource]? {
        switch self {
        case .all:
            return nil // Relevant for all sources
        case .lightDark:
            return [.native, .selfhst, .lobehub]
        case .iconWordmark:
            return [.devicons]
        }
    }
}

/// The SF Symbols categories, as in Apple's SF Symbols app. The keys and their icons come from
/// macOS (CoreGlyphs `categories.plist`); the names are the app's own, so they can be translated.
enum SFSymbolCategory {
    /// Display name for a category key. Unknown keys (from a newer macOS) get a readable fallback.
    static func displayName(for key: String) -> String {
        switch key {
        case "whatsnew": return String(localized: "What’s New", comment: "SF Symbols category: symbols added in the latest release.")
        case "draw": return String(localized: "Draw", comment: "SF Symbols category: symbols that support the Draw animation.")
        case "variable": return String(localized: "Variable", comment: "SF Symbols category: symbols with a variable value, e.g. signal bars.")
        case "multicolor": return String(localized: "Multicolor", comment: "SF Symbols category: symbols with their own colours.")
        case "communication": return String(localized: "Communication", comment: "SF Symbols category.")
        case "weather": return String(localized: "Weather", comment: "SF Symbols category.")
        case "maps": return String(localized: "Maps", comment: "SF Symbols category.")
        case "objectsandtools": return String(localized: "Objects & Tools", comment: "SF Symbols category.")
        case "devices": return String(localized: "Devices", comment: "SF Symbols category.")
        case "cameraandphotos": return String(localized: "Camera & Photos", comment: "SF Symbols category.")
        case "gaming": return String(localized: "Gaming", comment: "SF Symbols category.")
        case "connectivity": return String(localized: "Connectivity", comment: "SF Symbols category.")
        case "transportation": return String(localized: "Transportation", comment: "SF Symbols category.")
        case "automotive": return String(localized: "Automotive", comment: "SF Symbols category.")
        case "accessibility": return String(localized: "Accessibility", comment: "SF Symbols category.")
        case "privacyandsecurity": return String(localized: "Privacy & Security", comment: "SF Symbols category.")
        case "human": return String(localized: "Human", comment: "SF Symbols category: people and body parts.")
        case "home": return String(localized: "sfsymbols.category.home", defaultValue: "Home", comment: "SF Symbols category: house and home automation (not the start screen).")
        case "fitness": return String(localized: "Fitness", comment: "SF Symbols category.")
        case "nature": return String(localized: "Nature", comment: "SF Symbols category.")
        case "editing": return String(localized: "Editing", comment: "SF Symbols category.")
        case "textformatting": return String(localized: "Text Formatting", comment: "SF Symbols category.")
        case "media": return String(localized: "Media", comment: "SF Symbols category.")
        case "keyboard": return String(localized: "Keyboard", comment: "SF Symbols category.")
        case "commerce": return String(localized: "Commerce", comment: "SF Symbols category.")
        case "time": return String(localized: "Time", comment: "SF Symbols category.")
        case "health": return String(localized: "Health", comment: "SF Symbols category.")
        case "shapes": return String(localized: "Shapes", comment: "SF Symbols category.")
        case "arrows": return String(localized: "Arrows", comment: "SF Symbols category.")
        case "indices": return String(localized: "Indices", comment: "SF Symbols category: letters and numbers in shapes.")
        case "math": return String(localized: "Math", comment: "SF Symbols category.")
        default: return key.prefix(1).uppercased() + key.dropFirst()
        }
    }
}

struct IconAsset: Hashable {
    let label: String
    let format: IconFormat
    let url: URL
}

struct IconEntry: Identifiable, Hashable {
    let id: String
    let name: String
    let title: String
    let source: IconSource
    let aliases: [String]
    let categories: [String]
    let assets: [IconAsset]
    /// SF Symbols only: the first version of each platform that has the symbol,
    /// e.g. ["macOS": "13.0", "iOS": "16.0", …].
    var platformAvailability: [String: String] = [:]
    /// SF Symbols only: default position, grouped by Apple's category order (see the loader).
    var sortIndex: Int? = nil
    /// SF Symbols only: Apple's usage restriction, e.g. that a symbol may only refer to AirPlay.
    var usageNote: String? = nil

    /// For SF Symbols, `name` is the symbol name used with `Image(systemName:)`.
    var isSystemSymbol: Bool { source.isSystemSymbols }

    /// SF Symbols: ["macOS 13", "iOS 16", "watchOS 9", "tvOS 16", "visionOS 1"].
    var availabilityEntries: [String] {
        ["macOS", "iOS", "watchOS", "tvOS", "visionOS"].compactMap { platform -> String? in
            guard let version = platformAvailability[platform] else { return nil }
            // "13.0" → "13", "10.15" stays.
            let short = version.hasSuffix(".0") ? String(version.dropLast(2)) : version
            return "\(platform) \(short)"
        }
    }

    /// SF Symbols: "macOS 13 · iOS 16 · watchOS 9 · tvOS 16 · visionOS 1".
    var availabilityText: String? {
        let entries = availabilityEntries
        return entries.isEmpty ? nil : entries.joined(separator: " · ")
    }

    /// SF Symbols that have their own colours (Apple's "Multicolor" category).
    var supportsMulticolor: Bool { isSystemSymbol && categories.contains("multicolor") }

    /// Default order of SF Symbols (grouped by category); names without a position go last.
    static func symbolOrder(_ a: IconEntry, _ b: IconEntry) -> Bool {
        switch (a.sortIndex, b.sortIndex) {
        case let (x?, y?): return x < y
        case (.some, nil): return true
        case (nil, .some): return false
        case (nil, nil): return a.name < b.name
        }
    }

    private var rasterAssets: [IconAsset] {
        assets.filter { $0.format != .svg }
    }

    var availableFormats: [IconFormat] {
        var seen = Set<IconFormat>()
        var result: [IconFormat] = []
        for asset in assets where !seen.contains(asset.format) {
            seen.insert(asset.format)
            result.append(asset.format)
        }
        return result
    }

    var variantLabels: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for asset in assets where !seen.contains(asset.label) {
            seen.insert(asset.label)
            result.append(asset.label)
        }
        return result
    }

    /// The variant shown by default: always "Standard" when it exists. Light/Dark are only
    /// used when the user picks them explicitly (or when an icon has no standard version).
    /// For Devicons with multiple variants, "Icon" is preferred over "Wordmark".
    var defaultVariantLabel: String {
        if variantLabels.contains("Standard") { return "Standard" }
        // For Devicons: prefer "Icon" over "Wordmark"
        if source == .devicons && variantLabels.contains("Icon") { return "Icon" }
        return variantLabels.first ?? "Standard"
    }

    /// Whether this icon has a separate version for dark backgrounds.
    var hasDarkModeVariant: Bool {
        source.darkModeVariantLabel.map(variantLabels.contains) ?? false
    }

    /// The variant to show for the current appearance. In light mode this is always
    /// `defaultVariantLabel` (unchanged behaviour). In dark mode the source's dark-mode variant
    /// is used only when the standard icon itself is dark (`standardTone == .dark`): selfh.st's
    /// light variants are plain white, so a colourful logo would otherwise lose its colours.
    func defaultVariantLabel(darkMode: Bool, standardTone: IconTone?) -> String {
        if darkMode, standardTone == .dark, hasDarkModeVariant, let label = source.darkModeVariantLabel {
            return label
        }
        return defaultVariantLabel
    }

    /// User-facing name for a variant key. The keys ("Standard", "Light", "Dark") are internal identifiers.
    static func variantDisplayName(_ label: String) -> LocalizedStringResource {
        switch label {
        case "Standard":
            return LocalizedStringResource("Standard", comment: "Name of the default variant of an icon.")
        case "Light":
            return LocalizedStringResource("Light", comment: "Name of the light variant of an icon.")
        case "Dark":
            return LocalizedStringResource("Dark", comment: "Name of the dark variant of an icon.")
        case "Icon":
            return LocalizedStringResource("Icon", comment: "Name of the icon-only variant (Devicons).")
        case "Wordmark":
            return LocalizedStringResource("Wordmark", comment: "Name of the wordmark variant (Devicons).")
        default:
            return LocalizedStringResource(String.LocalizationValue(label))
        }
    }

    func asset(label: String, format: IconFormat) -> IconAsset? {
        assets.first { $0.label == label && $0.format == format }
    }

    /// The asset for a variant in the requested format, or the closest available one
    /// (PNG, then WebP, then SVG) when the source doesn't offer that format.
    func asset(label: String, preferring format: IconFormat) -> IconAsset? {
        let order = [format] + [IconFormat.png, .webp, .svg].filter { $0 != format }
        for candidate in order {
            if let asset = asset(label: label, format: candidate) { return asset }
        }
        return nil
    }

    func preferredAsset(label: String) -> IconAsset? {
        if let png = asset(label: label, format: .png) { return png }
        if let webp = asset(label: label, format: .webp) { return webp }
        return asset(label: label, format: .svg)
    }

    /// Thumbnail of the default variant, preferring raster formats (faster to decode) over SVG.
    var thumbnailURL: URL? {
        thumbnailURL(darkMode: false, standardTone: nil)
    }

    /// Thumbnail of the variant for the current appearance, preferring raster formats over SVG.
    func thumbnailURL(darkMode: Bool, standardTone: IconTone?) -> URL? {
        thumbnailURL(label: defaultVariantLabel(darkMode: darkMode, standardTone: standardTone))
    }

    /// Thumbnail of a variant, preferring raster formats (faster to decode) over SVG.
    func thumbnailURL(label: String) -> URL? {
        if let raster = rasterAssets.first(where: { $0.label == label }) { return raster.url }
        if let any = assets.first(where: { $0.label == label }) { return any.url }
        return rasterAssets.first?.url ?? assets.first?.url
    }

    func matches(_ query: String) -> Bool {
        if query.isEmpty { return true }
        let q = query.lowercased()
        if name.lowercased().contains(q) { return true }
        if title.lowercased().contains(q) { return true }
        if aliases.contains(where: { $0.lowercased().contains(q) }) { return true }
        if categories.contains(where: { $0.lowercased().contains(q) }) { return true }
        return false
    }

    func hasCategory(key: String) -> Bool {
        categories.contains { Self.categoryKey($0) == key }
    }

    /// Matching key for a category, so "Cloud-Computing" and "cloud computing" are treated as one.
    static func categoryKey(_ category: String) -> String {
        categoryDisplayName(category).lowercased()
    }

    /// Readable category name: hyphens become spaces and the first letter is capitalized
    /// ("AI-&-LLM-Platforms" → "AI & LLM Platforms", "automation" → "Automation").
    static func categoryDisplayName(_ category: String) -> String {
        let spaced = category
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .joined(separator: " ")
        return spaced.prefix(1).uppercased() + spaced.dropFirst()
    }

    /// Search relevance for an already-lowercased query; lower is better, `nil` means no match.
    private func searchRank(_ q: String) -> Int? {
        let name = name.lowercased()
        let title = title.lowercased()
        if name == q || title == q { return 0 }
        if name.hasPrefix(q) || title.hasPrefix(q) { return 1 }
        if name.contains(q) || title.contains(q) { return 2 }
        if aliases.contains(where: { $0.lowercased().contains(q) }) { return 3 }
        if categories.contains(where: { $0.lowercased().contains(q) }) { return 4 }
        return nil
    }

    /// Filters `icons` by `query` and orders them by relevance (exact, prefix, contains, alias, category).
    /// An empty query returns the icons unchanged.
    static func search(_ icons: [IconEntry], query: String) -> [IconEntry] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return icons }
        return icons
            .compactMap { icon in icon.searchRank(q).map { (icon, $0, icon.title.lowercased()) } }
            .sorted { ($0.1, $0.2) < ($1.1, $1.2) }
            .map(\.0)
    }

    static func displayTitle(from name: String) -> String {
        name.split(separator: "-")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}
