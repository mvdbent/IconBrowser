import Foundation

// MARK: - Native (dashboardicons.com / homarr-labs)

private struct NativeColors: Codable {
    let light: String?
    let dark: String?
}

private struct NativeEntryRaw: Codable {
    let aliases: [String]?
    let categories: [String]?
    let colors: NativeColors?
}

enum NativeLoader {
    private static let metadataURL = URL(string: "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons/metadata.json")!
    private static let base = "https://cdn.jsdelivr.net/gh/homarr-labs/dashboard-icons"

    private static func url(stem: String, format: IconFormat) -> URL? {
        URL(string: "\(base)/\(format.rawValue)/\(stem).\(format.rawValue)")
    }

    static func load() async throws -> [IconEntry] {
        let (data, _) = try await URLSession.shared.data(from: metadataURL)
        let raw = try JSONDecoder().decode([String: NativeEntryRaw].self, from: data)
        return raw.map { name, entry in
            var assets: [IconAsset] = []
            for format in IconFormat.allCases {
                if let standard = url(stem: name, format: format) {
                    assets.append(IconAsset(label: "Standard", format: format, url: standard))
                }
                if let light = entry.colors?.light, light != name, let u = url(stem: light, format: format) {
                    assets.append(IconAsset(label: "Light", format: format, url: u))
                }
                if let dark = entry.colors?.dark, dark != name, let u = url(stem: dark, format: format) {
                    assets.append(IconAsset(label: "Dark", format: format, url: u))
                }
            }
            return IconEntry(
                id: "native:\(name)",
                name: name,
                title: IconEntry.displayTitle(from: name),
                source: .native,
                aliases: entry.aliases ?? [],
                categories: entry.categories ?? [],
                assets: assets
            )
        }
    }
}

// MARK: - selfh.st

private struct SelfhstEntryRaw: Codable {
    let Name: String
    let Reference: String
    let SVG: String?
    let PNG: String?
    let WebP: String?
    let Light: String?
    let Dark: String?
    let Category: String?
    let Tags: String?
}

enum SelfhstLoader {
    private static let indexURL = URL(string: "https://cdn.jsdelivr.net/gh/selfhst/icons/index.json")!
    private static let base = "https://cdn.jsdelivr.net/gh/selfhst/icons"

    private static func url(stem: String, format: IconFormat) -> URL? {
        URL(string: "\(base)/\(format.rawValue)/\(stem).\(format.rawValue)")
    }

    static func load() async throws -> [IconEntry] {
        let (data, _) = try await URLSession.shared.data(from: indexURL)
        let raw = try JSONDecoder().decode([SelfhstEntryRaw].self, from: data)
        return raw.compactMap { entry -> IconEntry? in
            let reference = entry.Reference
            guard !reference.isEmpty else { return nil }

            var assets: [IconAsset] = []
            if entry.SVG == "Yes", let u = url(stem: reference, format: .svg) {
                assets.append(IconAsset(label: "Standard", format: .svg, url: u))
            }
            if entry.PNG == "Yes", let u = url(stem: reference, format: .png) {
                assets.append(IconAsset(label: "Standard", format: .png, url: u))
            }
            if entry.WebP == "Yes", let u = url(stem: reference, format: .webp) {
                assets.append(IconAsset(label: "Standard", format: .webp, url: u))
            }
            if entry.Light == "Yes" {
                for format in IconFormat.allCases where assets.contains(where: { $0.label == "Standard" && $0.format == format }) {
                    if let u = url(stem: "\(reference)-light", format: format) {
                        assets.append(IconAsset(label: "Light", format: format, url: u))
                    }
                }
            }
            if entry.Dark == "Yes" {
                for format in IconFormat.allCases where assets.contains(where: { $0.label == "Standard" && $0.format == format }) {
                    if let u = url(stem: "\(reference)-dark", format: format) {
                        assets.append(IconAsset(label: "Dark", format: format, url: u))
                    }
                }
            }
            guard !assets.isEmpty else { return nil }

            let tags = (entry.Tags ?? "")
                .split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }

            return IconEntry(
                id: "selfhst:\(reference)",
                name: reference,
                title: entry.Name,
                source: .selfhst,
                aliases: tags,
                categories: [entry.Category].compactMap { $0 },
                assets: assets
            )
        }
    }
}

// MARK: - LobeHub

private struct JSDelivrFlatFile: Codable {
    let name: String
}

private struct JSDelivrFlatListing: Codable {
    let files: [JSDelivrFlatFile]
}

private struct NpmLatestVersion: Codable {
    let version: String
}

enum LobeHubLoader {
    private static let svgBase = "https://cdn.jsdelivr.net/npm/@lobehub/icons-static-svg@latest"
    private static let pngBase = "https://cdn.jsdelivr.net/npm/@lobehub/icons-static-png@latest"

    private static func resolveLatestVersion(of package: String) async throws -> String {
        let url = URL(string: "https://registry.npmjs.org/\(package)/latest")!
        let (data, _) = try await URLSession.shared.data(from: url)
        return try JSONDecoder().decode(NpmLatestVersion.self, from: data).version
    }

    private static func flatFileStems(package: String, version: String, prefix: String) async throws -> Set<String> {
        let url = URL(string: "https://data.jsdelivr.com/v1/package/npm/\(package)@\(version)/flat")!
        let (data, _) = try await URLSession.shared.data(from: url)
        let listing = try JSONDecoder().decode(JSDelivrFlatListing.self, from: data)
        return Set(listing.files.compactMap { file -> String? in
            guard file.name.hasPrefix(prefix), file.name.hasSuffix(".png") else { return nil }
            let trimmed = file.name.dropFirst(prefix.count).dropLast(4)
            return String(trimmed)
        })
    }

    static func load() async throws -> [IconEntry] {
        let version = try await resolveLatestVersion(of: "@lobehub/icons-static-png")
        let darkNames = try await flatFileStems(package: "@lobehub/icons-static-png", version: version, prefix: "/dark/")

        var baseNames = Set<String>()
        for name in darkNames {
            if (name.hasSuffix("-color") || name.hasSuffix("-text")),
               let range = name.range(of: "-", options: .backwards) {
                let base = String(name[name.startIndex..<range.lowerBound])
                if darkNames.contains(base) {
                    baseNames.insert(base)
                    continue
                }
            }
            baseNames.insert(name)
        }

        return baseNames.map { name in
            var assets: [IconAsset] = []
            if let u = URL(string: "\(svgBase)/icons/\(name).svg") {
                assets.append(IconAsset(label: "Standard", format: .svg, url: u))
            }
            if darkNames.contains(name), let u = URL(string: "\(pngBase)/dark/\(name).png") {
                assets.append(IconAsset(label: "Dark", format: .png, url: u))
            }
            if let u = URL(string: "\(pngBase)/light/\(name).png") {
                assets.append(IconAsset(label: "Light", format: .png, url: u))
            }
            return IconEntry(
                id: "lobehub:\(name)",
                name: name,
                title: IconEntry.displayTitle(from: name),
                source: .lobehub,
                aliases: [],
                categories: ["AI"],
                assets: assets
            )
        }
    }
}

// MARK: - Simple Icons

private struct SimpleIconAliases: Codable {
    let aka: [String]?
}

private struct SimpleIconRaw: Codable {
    let title: String
    let slug: String?
    let aliases: SimpleIconAliases?
}

enum SimpleIconsLoader {
    private static let dataURL = URL(string: "https://cdn.jsdelivr.net/npm/simple-icons@latest/data/simple-icons.json")!
    private static let base = "https://cdn.jsdelivr.net/npm/simple-icons@latest/icons"

    private static func slug(for entry: SimpleIconRaw) -> String {
        if let slug = entry.slug, !slug.isEmpty { return slug }
        return entry.title.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func load() async throws -> [IconEntry] {
        let (data, _) = try await URLSession.shared.data(from: dataURL)
        let raw = try JSONDecoder().decode([SimpleIconRaw].self, from: data)
        return raw.compactMap { entry -> IconEntry? in
            let slug = slug(for: entry)
            guard !slug.isEmpty, let url = URL(string: "\(base)/\(slug).svg") else { return nil }
            return IconEntry(
                id: "simpleicons:\(slug)",
                name: slug,
                title: entry.title,
                source: .simpleIcons,
                aliases: entry.aliases?.aka ?? [],
                categories: [],
                assets: [IconAsset(label: "Standard", format: .svg, url: url)]
            )
        }
    }
}

// MARK: - Devicons (devicons.io)

/// JSON structure for devicons.io search-index.json entries
private struct DeviconsEntryRaw: Codable {
    let id: String
    let name: String
    let description: String?
    let icons: [String]
    let tags: [String]
    let deprecated: Bool
    let aliases: [String]?  // Optional: not all entries have aliases
}

/// Loads 1,401+ developer and technology icons from devicons.io
enum DeviconsLoader {
    private static let dataURL = URL(string: "https://devicons.io/search-index.json")!
    private static let base = "https://devicons.io/devicons/icons"

    static func load() async throws -> [IconEntry] {
        let (data, _) = try await URLSession.shared.data(from: dataURL)
        let raw = try JSONDecoder().decode([DeviconsEntryRaw].self, from: data)

        return raw.compactMap { entry in
            // Skip deprecated icons
            guard !entry.deprecated else { return nil }

            // Build assets for all available icon variants (e.g., "angular-icon", "angular")
            let assets: [IconAsset] = entry.icons.compactMap { iconName in
                guard let url = URL(string: "\(base)/\(iconName).svg") else { return nil }

                // Determine variant label
                let label: String
                if entry.icons.count == 1 {
                    // Single variant: use "Standard"
                    label = "Standard"
                } else if iconName.hasSuffix("-icon") {
                    // Icon-only/monochrome variant
                    label = "Icon"
                } else {
                    // Full color + wordmark variant
                    label = "Wordmark"
                }

                return IconAsset(label: label, format: .svg, url: url)
            }

            // Skip entries with no valid assets
            guard !assets.isEmpty else { return nil }

            return IconEntry(
                id: "devicons:\(entry.id)",
                name: entry.id,
                title: entry.name,
                source: .devicons,
                aliases: (entry.aliases ?? []) + entry.tags,
                categories: entry.tags,
                assets: assets
            )
        }
    }
}

// MARK: - SF Symbols (from macOS itself)

/// Reads the SF Symbols that the running macOS has, from the system's own symbol metadata.
///
/// There's no public API that lists all symbols. The names, search keywords, categories and
/// usage restrictions are in CoreGlyphs.bundle, which the sandbox can read. The format isn't
/// documented (checked on macOS 27.3, December 2026), so a changed schema shows up as a load
/// error for this source instead of a crash. Reading it at runtime keeps the list in step with
/// every macOS update.
enum SFSymbolsLoader {
    enum LoadError: LocalizedError {
        case unreadable(String)

        var errorDescription: String? {
            switch self {
            case .unreadable(let file):
                return String(localized: "The system’s symbol list (\(file)) couldn’t be read.", comment: "Load error of the SF Symbols source. The variable is a file name.")
            }
        }
    }

    private static let resources = URL(fileURLWithPath: "/System/Library/CoreServices/CoreGlyphs.bundle/Contents/Resources")

    static func load() async throws -> [IconEntry] {
        // name → release ("2019", "2022.1", …) and release → OS versions.
        let availability: [String: Any] = try plist("name_availability.plist")
        guard let symbols = availability["symbols"] as? [String: String],
              let releases = availability["year_to_release"] as? [String: [String: String]] else {
            throw LoadError.unreadable("name_availability.plist")
        }
        // Optional extras: the source still works without them.
        let keywords: [String: [String]] = (try? plist("symbol_search.plist")) ?? [:]
        let categories: [String: [String]] = (try? plist("symbol_categories.plist")) ?? [:]
        let restrictions: [String: String] = (try? plist("symbol_restrictions.strings")) ?? [:]
        let position = defaultOrder(names: Array(symbols.keys), categories: categories)

        let running = ProcessInfo.processInfo.operatingSystemVersion
        return symbols.compactMap { name, release in
            // Only symbols this macOS version has (the file belongs to the running system,
            // so this mainly guards against future schema changes).
            let platforms = releases[release] ?? [:]
            if let macOS = platforms["macOS"], !isAvailable(macOS, on: running) { return nil }
            return IconEntry(
                id: "sf:\(name)",
                name: name,
                title: name,
                source: .sfSymbols,
                aliases: keywords[name] ?? [],
                categories: categories[name] ?? [],
                assets: [],
                platformAvailability: platforms,
                sortIndex: position[name],
                usageNote: restrictions[name]
            )
        }
    }

    /// The SF Symbols app's own order isn't available, so symbols are grouped by their first
    /// topical category in Apple's category order (Communication, Weather, …, Math), and sorted
    /// by name within a group. Feature categories (What's New, Variable, …) don't count;
    /// symbols without a topical category come last.
    private static func defaultOrder(names: [String], categories: [String: [String]]) -> [String: Int] {
        let featureCategories: Set<String> = ["all", "whatsnew", "draw", "variable", "multicolor"]
        let rank = Dictionary(
            loadCategories().map(\.key).filter { !featureCategories.contains($0) }.enumerated().map { ($1, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        func group(_ name: String) -> Int {
            (categories[name] ?? []).compactMap { rank[$0] }.min() ?? Int.max
        }
        let sorted = names.sorted { a, b in
            let (ga, gb) = (group(a), group(b))
            return ga != gb ? ga < gb : a < b
        }
        return Dictionary(sorted.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Apple's category list in the SF Symbols app's order: key and the symbol that represents it.
    static func loadCategories() -> [(key: String, icon: String)] {
        guard let list: [[String: String]] = try? plist("categories.plist") else { return [] }
        return list.compactMap { item in
            guard let key = item["key"], key != "all" else { return nil }
            return (key, item["icon"] ?? "square.grid.2x2")
        }
    }

    private static func plist<T>(_ file: String) throws -> T {
        let data = try Data(contentsOf: resources.appendingPathComponent(file))
        guard let value = try PropertyListSerialization.propertyList(from: data, format: nil) as? T else {
            throw LoadError.unreadable(file)
        }
        return value
    }

    /// Compares a version like "13.0" or "27.3" with the running system.
    private static func isAvailable(_ version: String, on running: OperatingSystemVersion) -> Bool {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        let required = (parts.first ?? 0, parts.count > 1 ? parts[1] : 0)
        return (running.majorVersion, running.minorVersion) >= required
    }
}

// MARK: - AppCatalog (macOS apps from appcatalog.cloud)

private struct AppCatalogEntryRaw: Codable {
    let bundleId: String
    let name: String
    let description: String?
    let teamId: String?
    let iconUrl: String
    let aliases: [String]?
    let categories: [String]?
}

private struct AppCatalogData: Codable {
    let version: String
    let lastUpdated: String
    let source: String
    let iconCount: Int
    let icons: [AppCatalogEntryRaw]
}

enum AppCatalogLoader {
    enum LoadError: LocalizedError {
        case resourceNotFound
        case invalidFormat

        var errorDescription: String? {
            switch self {
            case .resourceNotFound:
                return String(localized: "The AppCatalog icon data file couldn't be found in the app bundle.", comment: "Load error when appcatalog-icons.json is missing")
            case .invalidFormat:
                return String(localized: "The AppCatalog icon data couldn't be read.", comment: "Load error when JSON is malformed")
            }
        }
    }

    static func load() async throws -> [IconEntry] {
        // Load from app bundle (like SF Symbols does with system files)
        guard let url = Bundle.main.url(forResource: "appcatalog-icons", withExtension: "json") else {
            throw LoadError.resourceNotFound
        }

        let data = try Data(contentsOf: url)
        let container = try JSONDecoder().decode(AppCatalogData.self, from: data)

        return container.icons.compactMap { entry -> IconEntry? in
            // Validate required fields
            guard !entry.bundleId.isEmpty,
                  !entry.name.isEmpty,
                  let iconURL = URL(string: entry.iconUrl) else {
                return nil
            }

            // AppCatalog only has PNG icons (no SVG/WebP variants)
            let asset = IconAsset(
                label: "Standard",
                format: .png,
                url: iconURL
            )

            return IconEntry(
                id: "appcatalog:\(entry.bundleId)",
                name: entry.bundleId,
                title: entry.name,
                source: .appCatalog,
                aliases: entry.aliases ?? [],
                categories: entry.categories ?? [],
                assets: [asset]
            )
        }
    }
}
