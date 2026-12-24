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
