import AppKit
import Observation
import Sparkle

/// Keeps the app up to date with Sparkle, using the appcast that each GitHub release publishes
/// (`SUFeedURL` in Info.plist).
///
/// Sparkle shows the update alert (new vs. current version, release notes, Install / Later /
/// Skip), the download and install progress, and asks before it quits and relaunches the app.
/// Its "Automatically download and install updates in the future" checkbox is the same setting
/// as `automaticallyDownloadsUpdates`, so it can be turned off again in Settings.
@MainActor
@Observable
final class AppUpdater: NSObject {
    /// False while a check or an update is already in progress.
    private(set) var canCheckForUpdates = false
    private(set) var lastUpdateCheckDate: Date?

    /// Check for updates on launch and once a day. Sparkle stores this itself.
    var automaticallyChecksForUpdates: Bool {
        didSet {
            guard updater.automaticallyChecksForUpdates != automaticallyChecksForUpdates else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecksForUpdates
        }
    }

    /// Download and install updates in the background, without asking first.
    var automaticallyDownloadsUpdates: Bool {
        didSet {
            guard updater.automaticallyDownloadsUpdates != automaticallyDownloadsUpdates else { return }
            updater.automaticallyDownloadsUpdates = automaticallyDownloadsUpdates
        }
    }

    /// Whether the automatic install option can be turned on (needs automatic checks).
    private(set) var allowsAutomaticUpdates = false

    @ObservationIgnored private var controller: SPUStandardUpdaterController!
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    private var updater: SPUUpdater { controller.updater }

    override init() {
        automaticallyChecksForUpdates = false
        automaticallyDownloadsUpdates = false
        super.init()

        // Starting the updater also schedules the automatic checks (on launch, then daily).
        controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: self
        )
        syncFromUpdater()

        // SPUUpdater's properties are KVO compliant; mirror them so SwiftUI updates, also when
        // they change from Sparkle's own alert (e.g. its "automatically install" checkbox).
        observations = [
            updater.observe(\.canCheckForUpdates) { [weak self] _, _ in self?.scheduleSync() },
            updater.observe(\.automaticallyChecksForUpdates) { [weak self] _, _ in self?.scheduleSync() },
            updater.observe(\.automaticallyDownloadsUpdates) { [weak self] _, _ in self?.scheduleSync() },
            updater.observe(\.allowsAutomaticUpdates) { [weak self] _, _ in self?.scheduleSync() },
            updater.observe(\.lastUpdateCheckDate) { [weak self] _, _ in self?.scheduleSync() },
        ]
    }

    /// The version this copy of the app is running, e.g. "1.0.2 (42)".
    var currentVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    /// "Check for Updates…": always shows a result, also when the app is up to date.
    func checkForUpdates() {
        NSApp.activate()
        controller.checkForUpdates(nil)
    }

    // MARK: - Private

    nonisolated private func scheduleSync() {
        Task { @MainActor [weak self] in self?.syncFromUpdater() }
    }

    private func syncFromUpdater() {
        canCheckForUpdates = updater.canCheckForUpdates
        lastUpdateCheckDate = updater.lastUpdateCheckDate
        allowsAutomaticUpdates = updater.allowsAutomaticUpdates
        if automaticallyChecksForUpdates != updater.automaticallyChecksForUpdates {
            automaticallyChecksForUpdates = updater.automaticallyChecksForUpdates
        }
        if automaticallyDownloadsUpdates != updater.automaticallyDownloadsUpdates {
            automaticallyDownloadsUpdates = updater.automaticallyDownloadsUpdates
        }
    }
}

// MARK: - SPUStandardUserDriverDelegate

extension AppUpdater: SPUStandardUserDriverDelegate {
    /// The app can run without a Dock icon (menu bar only). Opting in to gentle reminders keeps
    /// Sparkle from warning about that; the alert itself is still shown by Sparkle.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        // A scheduled check found an update: bring the app forward so the alert isn't hidden
        // behind other apps, which matters most when the app only lives in the menu bar.
        guard handleShowingUpdate, !state.userInitiated else { return }
        Task { @MainActor in NSApp.activate() }
    }
}
