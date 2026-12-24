import Foundation
import Observation

struct CategorySummary: Identifiable, Hashable {
    /// Lowercased name, used to match categories across sources.
    let key: String
    let name: String
    let count: Int
    var id: String { key }
}

@Observable
final class IconCatalog {
    private(set) var icons: [IconEntry] = []
    private(set) var isLoading = true
    private(set) var sourceErrors: [IconSource: String] = [:]
    private(set) var sourceCounts: [IconSource: Int] = [:]
    private(set) var categories: [CategorySummary] = []

    /// Categories with fewer icons than this are left out of the sidebar to keep it readable.
    private let minimumCategorySize = 5

    func count(for source: IconSource) -> Int {
        sourceCounts[source] ?? 0
    }

    func load() async {
        isLoading = true
        sourceErrors = [:]

        async let native = loadSafely(.native) { try await NativeLoader.load() }
        async let selfhst = loadSafely(.selfhst) { try await SelfhstLoader.load() }
        async let lobehub = loadSafely(.lobehub) { try await LobeHubLoader.load() }
        async let simpleIcons = loadSafely(.simpleIcons) { try await SimpleIconsLoader.load() }

        let results = await [native, selfhst, lobehub, simpleIcons]
        icons = results.flatMap { $0 }.sorted { $0.title.lowercased() < $1.title.lowercased() }
        summarize()
        isLoading = false
    }

    private func summarize() {
        var counts: [IconSource: Int] = [:]
        var categoryCounts: [String: (name: String, count: Int)] = [:]
        for icon in icons {
            counts[icon.source, default: 0] += 1
            // Count each category once per icon, using the normalized key; skip empty names.
            var seen = Set<String>()
            for category in icon.categories {
                let key = IconEntry.categoryKey(category)
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                categoryCounts[key, default: (IconEntry.categoryDisplayName(category), 0)].count += 1
            }
        }
        sourceCounts = counts
        categories = categoryCounts
            .filter { $0.value.count >= minimumCategorySize }
            .map { CategorySummary(key: $0.key, name: $0.value.name, count: $0.value.count) }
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
