import Foundation
import SwiftUI

extension Notification.Name {
    static let sourcePreferencesDidChange = Notification.Name("sourcePreferencesDidChange")
}

/// Manages which icon sources are enabled in the app.
/// Sources can be toggled on/off in Settings, affecting loading and visibility.
@Observable
class SourcePreferences {
    static let shared = SourcePreferences()

    /// JSON-encoded set of enabled source raw values, stored in UserDefaults.
    @ObservationIgnored
    @AppStorage("enabledSources") private var enabledSourcesRaw: String = ""

    /// Set of currently enabled icon sources.
    /// By default, all sources are enabled except AppCatalog (hidden feature).
    var enabledSources: Set<IconSource> {
        get {
            // If no saved state, return default (all except AppCatalog)
            if enabledSourcesRaw.isEmpty {
                return Set(IconSource.allCases.filter { $0 != .appCatalog })
            }

            // Decode from JSON
            guard let data = enabledSourcesRaw.data(using: .utf8),
                  let decoded = try? JSONDecoder().decode(Set<String>.self, from: data) else {
                // Fallback to default on corruption
                return Set(IconSource.allCases.filter { $0 != .appCatalog })
            }

            // Convert raw values to IconSource cases
            let sources = Set(decoded.compactMap { IconSource(rawValue: $0) })

            // Ensure at least one source is enabled
            return sources.isEmpty ? Set(IconSource.allCases.filter { $0 != .appCatalog }) : sources
        }
        set {
            // Encode to JSON
            let rawValues = Set(newValue.map { $0.rawValue })
            if let data = try? JSONEncoder().encode(rawValues),
               let jsonString = String(data: data, encoding: .utf8) {
                enabledSourcesRaw = jsonString
                // Post notification for cross-window updates
                NotificationCenter.default.post(name: .sourcePreferencesDidChange, object: nil)
            }
        }
    }

    /// Check if a specific source is enabled.
    func isEnabled(_ source: IconSource) -> Bool {
        return enabledSources.contains(source)
    }

    /// Enable or disable a specific source.
    /// Ensures at least one source remains enabled.
    func setEnabled(_ source: IconSource, _ enabled: Bool) {
        var current = enabledSources

        if enabled {
            current.insert(source)
        } else {
            // Don't allow disabling the last source
            if current.count > 1 {
                current.remove(source)
            }
        }

        enabledSources = current
    }

    /// Reset to default state (all sources except AppCatalog).
    func resetToDefaults() {
        enabledSources = Set(IconSource.allCases.filter { $0 != .appCatalog })
    }
}
