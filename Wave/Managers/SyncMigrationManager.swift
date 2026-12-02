import Foundation

/// Tracks the SwiftData / sync architecture version of the app and
/// upgrades the on-disk state when the running build expects a newer
/// version than the user currently has.
///
/// **Data-safety contract:** the migration *never* wipes local state
/// without a documented, version-pinned reason. The previous
/// behaviour ran a pauschal `removePersistentDomain` + Application
/// Support nuke whenever the marker key was absent — which on a
/// brand-new install (or any old install that pre-dated the marker)
/// looked identical to "needs migration" because
/// `UserDefaults.integer(forKey:)` collapses both cases to `0`. That
/// silently dropped local-only Articles / ReadingProgress / User on
/// every fresh-install or build-update where the marker hadn't been
/// written yet.
///
/// Current behaviour:
/// - **Marker missing entirely** → write the current version, do
///   nothing destructive. New installs and old-builds-without-marker
///   are treated as "already at current" rather than as "needs reset".
/// - **Marker present, older than `currentArchitectureVersion`** →
///   route to a per-version migration step. Today there is no
///   destructive v1→v2 step in production — the previous wipe was
///   only relevant for internal beta builds. If a future version
///   needs a destructive change, add an explicit
///   `migrateFromV<N>(to: V<N+1>)` step here with version-pinned
///   logic, never a pauschal store nuke.
enum SyncMigrationManager {
    nonisolated private static let architectureVersionKey = "syncArchitectureVersion"
    nonisolated private static let currentArchitectureVersion = 2

    nonisolated static func performStartupMigrationIfNeeded(
        defaults: UserDefaults = .standard,
        isRunningTests: Bool? = nil,
        performLocalReset: () -> Void = hardResetLocalState
    ) {
        let runningTests = isRunningTests ?? (ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil)
        guard !runningTests else { return }

        // Detect "marker missing entirely" vs "marker present but
        // older". `defaults.integer(forKey:)` collapses both to `0`,
        // so we read via `object(forKey:)` first.
        guard let stored = defaults.object(forKey: architectureVersionKey) as? Int else {
            // Fresh install or pre-marker build — record the current
            // version so subsequent launches are no-ops, but never
            // touch existing local state.
            defaults.set(currentArchitectureVersion, forKey: architectureVersionKey)
            return
        }

        guard stored < currentArchitectureVersion else { return }

        // Per-version migration steps go here. Currently no
        // destructive v1→v2 step is required in production — the
        // previous global-reset path was only meaningful for
        // internal beta builds and is intentionally not run on
        // shipped installs. Just bump the marker.
        //
        // If a future architecture version genuinely requires a
        // local reset (e.g. SwiftData schema change that bypasses
        // lightweight migration), call `performLocalReset()` here
        // *only* under an explicit `if stored < N` guard — and pair
        // it with an OPML-export prompt or backup so the user can
        // recover their subscriptions.
        defaults.set(currentArchitectureVersion, forKey: architectureVersionKey)
    }

    /// Destructive local reset retained as a primitive for explicit,
    /// version-pinned migration steps and as the manual reset path
    /// in `AccountSettingsView`. Not run by
    /// `performStartupMigrationIfNeeded` in current production
    /// builds.
    nonisolated static func hardResetLocalState() {
        let fileManager = FileManager.default

        if let bundleID = Bundle.main.bundleIdentifier {
            UserDefaults.standard.removePersistentDomain(forName: bundleID)
            UserDefaults.standard.synchronize()
        }

        if let appSupportURL = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            try? fileManager.removeItem(at: appSupportURL)
            try? fileManager.createDirectory(at: appSupportURL, withIntermediateDirectories: true)
        }

        if let cachesURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first {
            try? fileManager.removeItem(at: cachesURL.appendingPathComponent("OfflineArticles", isDirectory: true))
        }
    }
}
