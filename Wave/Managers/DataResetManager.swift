import Foundation
import OSLog
import SwiftData

/// Shared wipe pipeline for Settings data-reset actions.
///
/// **Local reset** must delete every on-device record — including
/// `RSSFeed` / `Folder` — without pushing those deletes to CloudKit.
/// Otherwise a later Apple re-link would find an empty remote zone.
/// Callers force a local-only container (`useICloudSync = false` +
/// runtime reload) before wiping, or defer the wipe to the next launch
/// via `pendingLocalDataWipe` once the process starts with a local-only
/// cloud configuration.
@MainActor
enum DataResetManager {

    enum LocalResetOutcome: Equatable {
        /// Full wipe ran against a confirmed local-only container.
        case completedInSession
        /// CloudKit detach failed; only local-store entities were cleared
        /// and `pendingLocalDataWipe` schedules the feed/folder wipe.
        case deferredToNextLaunch
    }

    /// Wipes every SwiftData entity Wave persists and the files of retired,
    /// corrupt stores (B-077). Does not touch UserDefaults or the offline
    /// file cache — callers own those.
    /// Caller must guarantee CloudKit is detached when remote feed/folder
    /// data must survive.
    ///
    /// Retired stores go first: if they cannot be removed, nothing is
    /// deleted and the error reaches the caller, so a reset never reports
    /// success while old content stays on the device (user decision
    /// 2026-11-12: "delete all data" includes those copies).
    static func wipeAllContent(
        in context: ModelContext,
        storeDirectory: URL = .applicationSupportDirectory,
        defaults: UserDefaults = .standard
    ) throws {
        try StoreRecovery.removeRetiredStores(in: storeDirectory, defaults: defaults)
        try deleteAll(RSSFeed.self, in: context)
        try deleteAll(Folder.self, in: context)
        // Cloud profile card must die with “Alles inkl. iCloud löschen”
        // and with detach-then-wipe local reset (same store as feeds).
        try deleteAll(SyncedProfile.self, in: context)
        try wipeLocalStoreEntitiesOnly(in: context)
    }

    /// Clears entities that live in the never-CloudKit local store.
    ///
    /// **Must not** read or write `RSSFeed` / `Folder`. Safe to call while
    /// the live container is still CloudKit-backed (e.g. after a failed
    /// detach reload): only `WaveLocal` rows are touched, so nothing is
    /// scheduled for remote upload.
    static func wipeLocalStoreEntitiesOnly(in context: ModelContext) throws {
        // Delete articles and local feed counters directly — do not
        // route through `UnreadCountService`, which would recreate
        // `FeedLocalState` rows while wiping.
        try deleteAll(Article.self, in: context)
        try deleteAll(FeedLocalState.self, in: context)
        try deleteAll(ReadingProgress.self, in: context)
        try deleteAll(ReadingProfile.self, in: context)
        try deleteAll(ReadingStats.self, in: context)
        try deleteAll(User.self, in: context)
        try context.save()
        ArticleSpotlightIndexer.requestRemoval()
    }

    /// Turns sync off and **always** reloads the live container so
    /// `WaveCloud` uses `cloudKitDatabase: .none`.
    ///
    /// Must not short-circuit on an already-false `useICloudSync` flag:
    /// `unlinkApple()` writes the flag before the live container is rebuilt.
    /// Settings sign-out therefore always calls this path (or keeps the
    /// restart flag if reload throws). A full local wipe is only safe
    /// against a freshly reloaded local store.
    ///
    /// - Note: On throw, `useICloudSync` is already `false` while the
    ///   live container may still be the previous CloudKit instance.
    static func ensureLocalOnlyContainer(
        defaults: UserDefaults = .standard,
        runtime: AppContainerProviding
    ) throws {
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        try runtime.reloadForCurrentPolicy()
    }

    /// Detach CloudKit, then either wipe everything in-session or fall
    /// back to local-store-only cleanup + deferred feed/folder wipe.
    /// Reads `runtime.modelContainer` again after a successful reload so
    /// the full wipe targets the reloaded local-only store.
    static func performLocalReset(
        defaults: UserDefaults = .standard,
        runtime: AppContainerProviding
    ) throws -> LocalResetOutcome {
        let preDetachContainer = runtime.modelContainer
        do {
            try ensureLocalOnlyContainer(defaults: defaults, runtime: runtime)
        } catch {
            let context = ModelContext(preDetachContainer)
            try wipeLocalStoreEntitiesOnly(in: context)
            applyLocalResetDefaults(defaults, deferWipeToNextLaunch: true)
            return .deferredToNextLaunch
        }

        let context = ModelContext(runtime.modelContainer)
        try wipeAllContent(in: context)
        applyLocalResetDefaults(defaults, deferWipeToNextLaunch: false)
        return .completedInSession
    }

    /// UserDefaults side of a local reset: allowlisted clear, force sync
    /// off, demand restart, and clear any deferred-wipe marker after a
    /// successful in-session wipe.
    static func applyLocalResetDefaults(
        _ defaults: UserDefaults = .standard,
        deferWipeToNextLaunch: Bool = false
    ) {
        Constants.UserDefaultsKeys.clearForLocalReset(defaults)
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
        defaults.set(
            deferWipeToNextLaunch,
            forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe
        )
    }

    /// Launch hook: if a previous local reset could not detach CloudKit
    /// in-session, finish the full wipe against the now-local container.
    static func performPendingLocalWipeIfNeeded(
        container: ModelContainer,
        defaults: UserDefaults = .standard,
        isPersistentContainer: Bool? = nil
    ) {
        let pendingKey = Constants.UserDefaultsKeys.pendingLocalDataWipe
        guard defaults.bool(forKey: pendingKey) else { return }
        // In-memory last resort (B-077) or isolated DEBUG UI-test launch: wiping it
        // would delete nothing on disk yet clear the marker, and the real data would
        // reappear later. Keep the marker until a launch opens the stores on disk.
        let persistent: Bool
        if let isPersistentContainer {
            persistent = isPersistentContainer
        } else {
            #if DEBUG
            persistent = !ModelContainerFactory.isRunningInMemory && !UITestLaunchOptions.isIsolatedInMemoryLaunch()
            #else
            persistent = !ModelContainerFactory.isRunningInMemory
            #endif
        }
        guard persistent else { return }

        // Defense: never wipe feeds while the process still thinks sync
        // is on — that would schedule CloudKit deletes.
        if defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) {
            defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
            // Container was already built for this process with sync on;
            // keep the pending flag and force another restart.
            defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
            return
        }

        let context = ModelContext(container)
        do {
            try wipeAllContent(in: context)
            defaults.set(false, forKey: pendingKey)
        } catch {
            // Leave the flag set so the next launch retries.
            Logger.icloud.error("Pending local wipe failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func deleteAll<T: PersistentModel>(
        _ type: T.Type,
        in context: ModelContext
    ) throws {
        let items = try context.fetch(FetchDescriptor<T>())
        for item in items {
            context.delete(item)
        }
    }
}
