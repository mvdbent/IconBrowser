import Foundation

enum IconFormat: String, CaseIterable, Identifiable {
    case svg, png, webp
    var id: String { rawValue }
}

enum IconSource: String, CaseIterable, Identifiable {
    case native, selfhst, lobehub, simpleIcons

    var id: String { rawValue }

    var label: String {
        switch self {
        case .native: return "Dashboard Icons"
        case .selfhst: return "selfh.st"
        case .lobehub: return "LobeHub"
        case .simpleIcons: return "Simple Icons"
        }
    }

    /// Brand names in `label` are not translated; this short description is.
    var summary: LocalizedStringResource {
        switch self {
        case .native: return LocalizedStringResource("The collection from dashboardicons.com", comment: "Description of the Dashboard Icons source on the start screen.")
        case .selfhst: return LocalizedStringResource("Icons for self-hosted apps", comment: "Description of the selfh.st icon source on the start screen.")
        case .lobehub: return LocalizedStringResource("Logos of AI services and models", comment: "Description of the LobeHub icon source on the start screen.")
        case .simpleIcons: return LocalizedStringResource("Brand logos as SVG", comment: "Description of the Simple Icons source on the start screen.")
        }
    }

    /// The public website of the collection, where people can browse it and read how to use it.
    var websiteURL: URL? {
        switch self {
        case .native: return URL(string: "https://dashboardicons.com")
        case .selfhst: return URL(string: "https://selfh.st/icons")
        case .lobehub: return URL(string: "https://lobehub.com/icons")
        case .simpleIcons: return URL(string: "https://simpleicons.org")
        }
    }

    /// The GitHub repository of the collection (source files, license, contributions).
    var repositoryURL: URL? {
        switch self {
        case .native: return URL(string: "https://github.com/homarr-labs/dashboard-icons")
        case .selfhst: return URL(string: "https://github.com/selfhst/icons")
        case .lobehub: return URL(string: "https://github.com/lobehub/lobe-icons")
        case .simpleIcons: return URL(string: "https://github.com/simple-icons/simple-icons")
        }
    }

}

/// What the main window is showing: the start screen or a (filtered) set of icons.
enum BrowseScope: Hashable {
    case home
    case all
    case source(IconSource)
    case category(String)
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
    var defaultVariantLabel: String {
        if variantLabels.contains("Standard") { return "Standard" }
        return variantLabels.first ?? "Standard"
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
        default:
            return LocalizedStringResource(String.LocalizationValue(label))
        }
    }

    func asset(label: String, format: IconFormat) -> IconAsset? {
        assets.first { $0.label == label && $0.format == format }
    }

    func preferredAsset(label: String) -> IconAsset? {
        if let png = asset(label: label, format: .png) { return png }
        if let webp = asset(label: label, format: .webp) { return webp }
        return asset(label: label, format: .svg)
    }

    /// Thumbnail of the default variant, preferring raster formats (faster to decode) over SVG.
    var thumbnailURL: URL? {
        let label = defaultVariantLabel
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
