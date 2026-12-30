import Foundation
import Observation

/// An SF Symbols category in the sidebar, with Apple's symbol for it.
struct SymbolCategorySummary: Identifiable, Hashable {
    let key: String
    let name: String
    let icon: String
    let count: Int
    var id: String { key }
}

struct CategorySummary: Identifiable, Hashable {
    /// Lowercased name, used to match categories across sources.
    let key: String
    let name: String
    let icon: String
    let count: Int
    var id: String { key }

    /// Returns an appropriate SF Symbol icon for a category key.
    static func icon(for key: String) -> String {
        // Map category keys to SF Symbol icons
        switch key.lowercased() {
        // AI & LLM
        case let k where k.contains("ai") || k.contains("llm") || k.contains("machine learning"):
            return "cpu.fill"
        // Analytics & Data
        case let k where k.contains("analytics") || k.contains("data"):
            return "chart.bar.fill"
        // Automation
        case let k where k.contains("automation") || k.contains("workflow"):
            return "gearshape.2.fill"
        // Cloud & Infrastructure
        case let k where k.contains("cloud") || k.contains("infrastructure"):
            return "cloud.fill"
        // Communication & Chat
        case let k where k.contains("communication") || k.contains("chat") || k.contains("messaging"):
            return "bubble.left.and.bubble.right.fill"
        // Container & Docker
        case let k where k.contains("container") || k.contains("docker"):
            return "shippingbox.fill"
        // Database
        case let k where k.contains("database") || k.contains("storage"):
            return "externaldrive.fill"
        // Development & Tools
        case let k where k.contains("development") || k.contains("developer") || k.contains("tools"):
            return "hammer.fill"
        // Finance & Payment
        case let k where k.contains("finance") || k.contains("payment") || k.contains("money"):
            return "dollarsign.circle.fill"
        // Gaming
        case let k where k.contains("game") || k.contains("gaming"):
            return "gamecontroller.fill"
        // Home Automation
        case let k where k.contains("home") || k.contains("smart"):
            return "homekit"
        // Media & Entertainment
        case let k where k.contains("media") || k.contains("entertainment") || k.contains("streaming"):
            return "play.rectangle.fill"
        // Monitoring & Observability
        case let k where k.contains("monitoring") || k.contains("observability"):
            return "chart.xyaxis.line"
        // Network & VPN
        case let k where k.contains("network") || k.contains("vpn"):
            return "network"
        // Password & Security
        case let k where k.contains("password") || k.contains("security") || k.contains("auth"):
            return "lock.shield.fill"
        // Productivity & Office
        case let k where k.contains("productivity") || k.contains("office"):
            return "rectangle.stack.fill"
        // Social Media
        case let k where k.contains("social"):
            return "person.2.fill"
        // Web & Browser
        case let k where k.contains("web") || k.contains("browser"):
            return "globe"
        // Default
        default:
            return "folder.fill"
        }
    }
}

@Observable
final class IconCatalog {
    private(set) var icons: [IconEntry] = []
    private(set) var isLoading = true
    private(set) var sourceErrors: [IconSource: String] = [:]
    private(set) var sourceCounts: [IconSource: Int] = [:]
    private(set) var categories: [CategorySummary] = []
    /// Icons from the logo collections, i.e. everything except SF Symbols ("All Icons").
    private(set) var logoCount = 0
    /// SF Symbols categories in the SF Symbols app's order, without empty ones.
    private(set) var symbolCategories: [SymbolCategorySummary] = []

    /// Categories with fewer icons than this are left out of the sidebar to keep it readable.
    private let minimumCategorySize = 5

    func count(for source: IconSource) -> Int {
        sourceCounts[source] ?? 0
    }

    func load() async {
        isLoading = true
        sourceErrors = [:]

        let prefs = SourcePreferences.shared

        // Load only enabled sources in parallel
        let results = await withTaskGroup(of: (IconSource, [IconEntry]).self) { group in
            // Add tasks for each enabled source
            if prefs.isEnabled(.native) {
                group.addTask { (.native, await self.loadSafely(.native) { try await NativeLoader.load() }) }
            }
            if prefs.isEnabled(.selfhst) {
                group.addTask { (.selfhst, await self.loadSafely(.selfhst) { try await SelfhstLoader.load() }) }
            }
            if prefs.isEnabled(.lobehub) {
                group.addTask { (.lobehub, await self.loadSafely(.lobehub) { try await LobeHubLoader.load() }) }
            }
            if prefs.isEnabled(.simpleIcons) {
                group.addTask { (.simpleIcons, await self.loadSafely(.simpleIcons) { try await SimpleIconsLoader.load() }) }
            }
            if prefs.isEnabled(.devicons) {
                group.addTask { (.devicons, await self.loadSafely(.devicons) { try await DeviconsLoader.load() }) }
            }
            if prefs.isEnabled(.sfSymbols) {
                group.addTask { (.sfSymbols, await self.loadSafely(.sfSymbols) { try await SFSymbolsLoader.load() }) }
            }
            if prefs.isEnabled(.appCatalog) {
                group.addTask { (.appCatalog, await self.loadSafely(.appCatalog) { try await AppCatalogLoader.load() }) }
            }

            // Collect all results
            var allResults: [[IconEntry]] = []
            for await (_, entries) in group {
                allResults.append(entries)
            }
            return allResults
        }

        icons = results.flatMap { $0 }.sorted { $0.title.lowercased() < $1.title.lowercased() }
        summarize()
        isLoading = false
    }

    private func summarize() {
        var counts: [IconSource: Int] = [:]
        var categoryCounts: [String: (name: String, count: Int)] = [:]
        var symbolCategoryCounts: [String: Int] = [:]
        for icon in icons {
            counts[icon.source, default: 0] += 1
            // SF Symbols have their own category list; the other one is about logos.
            guard icon.source.isLogoCollection else {
                for key in icon.categories { symbolCategoryCounts[key, default: 0] += 1 }
                continue
            }
            // Count each category once per icon, using the normalized key; skip empty names.
            var seen = Set<String>()
            for category in icon.categories {
                let key = IconEntry.categoryKey(category)
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                categoryCounts[key, default: (IconEntry.categoryDisplayName(category), 0)].count += 1
            }
        }
        sourceCounts = counts
        symbolCategories = SFSymbolsLoader.loadCategories().compactMap { category in
            guard let count = symbolCategoryCounts[category.key], count > 0 else { return nil }
            return SymbolCategorySummary(
                key: category.key,
                name: SFSymbolCategory.displayName(for: category.key),
                icon: category.icon,
                count: count
            )
        }
        logoCount = IconSource.allCases.filter(\.isLogoCollection).reduce(0) { $0 + (counts[$1] ?? 0) }
        categories = categoryCounts
            .filter { $0.value.count >= minimumCategorySize }
            .map { CategorySummary(key: $0.key, name: $0.value.name, icon: CategorySummary.icon(for: $0.key), count: $0.value.count) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func loadSafely(_ source: IconSource, _ operation: @escaping () async throws -> [IconEntry]) async -> [IconEntry] {
        do {
            return try await operation()
        } catch {
            sourceErrors[source] = error.localizedDescription
            return []
        }
    }
}
