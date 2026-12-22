import Foundation
import OSLog
import SwiftData

enum ModelContainerFactory {
    /// The CURRENT process-wide container shared by the app UI and App
    /// Intents. Intents run in the app process — a second *live* CloudKit
    /// container over the same store files would corrupt consistency, so
    /// UI and intents must go through this property.
    ///
    /// The headless BGTask may open its own container for the task
    /// lifetime. `reloadCurrent()` (and DEBUG `setCurrent`) notifies
    /// reload observers so that cache is dropped on every policy
    /// swap, unlink, or wipe reload — two stacks must not outlive a
    /// container generation.
    ///
    /// "Current" because the container can be rebuilt at runtime: when the
    /// sync policy changes (e.g. the user activates iCloud sync during
    /// onboarding), `AppContainerRuntime.reloadForCurrentPolicy()` calls
    /// `reloadCurrent()`, which swaps this property to the new instance.
    /// The factory is the single source of truth — after a reload,
    /// `current` and the runtime's published container are always the
    /// same instance, so intents never write through a stale container.
    ///
    /// **Initialization semantics (two separate paths — keep them separate):**
    ///
    /// - **Launch (`buildWithFallback`)**: used for the lazy initial value of
    ///   `current`. If the CloudKit-backed container fails, it silently
    ///   disables iCloud sync and retries locally. If even the local
    ///   container fails, `recoverUnreadableStore` switches only provably
    ///   corrupt stores to fresh files (leaving the old ones untouched) or
    ///   runs in memory (B-077).
    ///
    /// - **Runtime reload (`reloadCurrent`)**: strict and throwing — no
    ///   fallback. If the CloudKit-backed container fails, the error
    ///   propagates to the caller. `OnboardingSyncActivationManager` relies
    ///   on this throw to return `.deferredToNextLaunch` and keep
    ///   `syncPolicyRestartRequired = true`. Silently swallowing the error
    ///   here would make a CloudKit failure look like a successful activation
    ///   and clear the restart flag prematurely.
    @MainActor
    private(set) static var current: ModelContainer = buildWithFallback()

    /// Reload listeners (background refresh cache, tests). Multicast so a
    /// later registrant cannot overwrite the BG invalidation hook.
    @MainActor
    private static var reloadObservers: [UUID: () -> Void] = [:]

    /// Registers a callback for a successful process-wide container swap.
    @MainActor
    @discardableResult
    static func addReloadObserver(_ body: @escaping () -> Void) -> UUID {
        let id = UUID()
        reloadObservers[id] = body
        return id
    }

    @MainActor
    static func removeReloadObserver(_ id: UUID) {
        reloadObservers.removeValue(forKey: id)
    }

    @MainActor
    private static func notifyReloadObservers() {
        for observer in reloadObservers.values {
            observer()
        }
    }

    /// Rebuilds the container for the current sync policy and publishes it
    /// as `current`.
    ///
    /// **Strict semantics — no fallback.** Unlike the lazy initial value of
    /// `current` (which uses `buildWithFallback`), this method propagates
    /// errors directly. A failed reload leaves `current` unchanged so the
    /// app and App Intents keep operating on the previous consistent
    /// container until the next launch.
    ///
    /// `OnboardingSyncActivationManager.activateIfNeeded` depends on this
    /// throw: a CloudKit failure must surface as `.deferredToNextLaunch` so
    /// the `syncPolicyRestartRequired` flag stays set and the next launch
    /// can retry. Do NOT add a fallback here.
    @MainActor
    @discardableResult
    static func reloadCurrent() throws -> ModelContainer {
        let container = try makeModelContainer()   // No fallback — failure propagates.
        current = container                         // Only updated on success; a failed reload leaves the previous container current.
        isRunningInMemory = false                   // A real store is open again.
        notifyReloadObservers()
        return container
    }

    /// Directly sets `current` to the supplied container.
    ///
    /// **For testing only.** Allows unit tests to inject an in-memory
    /// container without triggering a full rebuild via `reloadCurrent()`.
    /// Gated to DEBUG so production code can never call this accidentally.
    #if DEBUG
    @MainActor
    static func setCurrent(_ container: ModelContainer) {
        current = container
        notifyReloadObservers()
    }
    #endif

    /// If the (possibly CloudKit-backed) container fails to initialise,
    /// disable the iCloud-sync toggle and retry strictly locally. If that
    /// fails too, the store itself is unreadable: hand over to
    /// `recoverUnreadableStore` instead of crashing on every launch.
    @MainActor
    private static func buildWithFallback() -> ModelContainer {
        #if DEBUG
        if UITestLaunchOptions.isIsolatedInMemoryLaunch() {
            do {
                return try makeModelContainer(inMemory: true)
            } catch {
                fatalError("Could not build in-memory UI test container: \(error)")
            }
        }
        #endif
        do {
            return try makeModelContainer()
        } catch {
            Logger.persistence.error("Container failed, retrying without iCloud: \(String(describing: error), privacy: .private)")
            do {
                // Last-resort local container without CloudKit.
                UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
                return try makeModelContainer()
            } catch let localError {
                return recoverUnreadableStore(after: localError)
            }
        }
    }

    /// `true` while the current container is the in-memory last resort
    /// (B-077). Cleared by a successful `reloadCurrent()`. Not persisted.
    @MainActor
    private(set) static var isRunningInMemory = false

    #if DEBUG
    @MainActor
    static func setRunningInMemoryForTesting(_ value: Bool) {
        isRunningInMemory = value
    }
    #endif

    /// Starts Wave even though its stores cannot be opened (B-077).
    ///
    /// SwiftData's error looks the same for corruption, a full disk, a
    /// failed migration and files locked by data protection, so the
    /// decision comes from SQLite's own check of each store
    /// (`StoreRecovery.decide`):
    /// - **Cannot be checked** (locked, permission, I/O): stop as before.
    ///   No file is touched and no write silently goes to memory; the next
    ///   launch after unlock opens the files normally.
    /// - **Provably corrupt**: no file moves. The corrupt store stays where
    ///   it is — it *is* the backup — and Wave switches to a fresh store
    ///   under a new file name (`StoreFileNames`). A healthy partner store
    ///   keeps its name and data.
    /// - **Unknown cause** (all stores healthy, missing or out of check
    ///   time): touch nothing and run this launch in memory.
    @MainActor
    static func recoverUnreadableStore(
        after error: Error,
        storeDirectory: URL? = nil,
        defaults: UserDefaults = .standard,
        now: Date = .now,
        fileManager: FileManager = .default,
        openStore: ((StoreFileNames) throws -> ModelContainer)? = nil
    ) -> ModelContainer {
        Logger.persistence.fault("Store could not be opened: \(String(describing: error), privacy: .private)")
        let names = StoreFileNames.current(in: defaults)
        let directory = storeDirectory ?? .applicationSupportDirectory
        let stores = [
            (url: names.url(for: .local, in: directory), store: StoreFileNames.Store.local),
            (url: names.url(for: .cloud, in: directory), store: StoreFileNames.Store.cloud)
        ].map { entry in
            (url: entry.url, store: entry.store, health: StoreRecovery.health(of: entry.url, fileManager: fileManager))
        }
        for store in stores {
            Logger.persistence.notice("\(store.url.lastPathComponent, privacy: .public): \(String(describing: store.health), privacy: .public)")
        }

        switch StoreRecovery.decide(stores.map { ($0.url, $0.health) }) {
        case .stopUntouched:
            fatalError("Store files cannot be checked (locked or I/O); leaving them untouched: \(stores.map { "\($0.url.lastPathComponent)=\($0.health)" })")

        case .runInMemory:
            return makeInMemoryContainer()

        case .moveAside(let corruptURLs):
            var replaced = names
            for store in stores where corruptURLs.contains(store.url) {
                replaced = replaced.replacing(store.store, now: now)
            }
            // One write: the new names, the retired ones (for "delete all
            // data") and the notice. If it does not persist, the next launch
            // simply recovers again; nothing is ever lost or split.
            replaced.save(to: defaults)
            defaults.set(StoreRecoveryOutcome.replaced.rawValue, forKey: Constants.UserDefaultsKeys.storeRecoveryNotice)
            Logger.persistence.notice("Switched to fresh store(s) \(replaced.local, privacy: .public) / \(replaced.cloud, privacy: .public)")
            do {
                return try (openStore ?? { try makeModelContainer(storeDirectory: storeDirectory, storeNames: $0) })(replaced)
            } catch {
                Logger.persistence.fault("Fresh store failed to open: \(String(describing: error), privacy: .private)")
                return makeInMemoryContainer()
            }
        }
    }

    @MainActor
    private static func makeInMemoryContainer() -> ModelContainer {
        isRunningInMemory = true
        do {
            return try makeModelContainer(inMemory: true)
        } catch {
            fatalError("Even an in-memory container failed: \(error)")
        }
    }

    /// - Parameters:
    ///   - storeDirectory: Tests only. `nil` keeps SwiftData's default
    ///     location (Application Support) so existing stores are found.
    ///   - storeNames: Which store files to open; defaults to the persisted
    ///     names (B-077), so launch, reload, App Intents and the background
    ///     task always open the same files.
    ///   - inMemory: Last-resort launch when no store can be opened.
    @MainActor
    static func makeModelContainer(
        storeDirectory: URL? = nil,
        storeNames: StoreFileNames? = nil,
        isRunningTests: Bool? = nil,
        inMemory: Bool = false
    ) throws -> ModelContainer {
        let schema = Schema([
            RSSFeed.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self, FeedLocalState.self
        ])
        let runningTests = isRunningTests ?? Constants.Runtime.isRunningTests
        let useICloudSync = !runningTests && !inMemory
            && UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync)

        let configurations = makeConfigurations(
            storeDirectory: storeDirectory,
            storeNames: storeNames ?? StoreFileNames.current(in: .standard),
            useICloudSync: useICloudSync,
            inMemory: inMemory
        )
        return try ModelContainer(for: schema, configurations: [configurations.cloud, configurations.local])
    }

    @MainActor
    private static func makeConfigurations(
        storeDirectory: URL?,
        storeNames: StoreFileNames,
        useICloudSync: Bool,
        inMemory: Bool
    ) -> (cloud: ModelConfiguration, local: ModelConfiguration) {
        let cloudSchema = Schema([RSSFeed.self, Folder.self, SyncedProfile.self])
        let localSchema = Schema([
            Article.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            FeedLocalState.self
        ])
        let cloudKitDatabase: ModelConfiguration.CloudKitDatabase = useICloudSync ? .automatic : .none

        // Unchanged names in the default folder keep the exact initializer
        // Wave always used, so existing stores are found as before.
        if inMemory || (storeDirectory == nil && storeNames == .original) {
            return (
                ModelConfiguration("WaveCloud", schema: cloudSchema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: cloudKitDatabase),
                ModelConfiguration("WaveLocal", schema: localSchema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none)
            )
        }
        let directory = storeDirectory ?? .applicationSupportDirectory
        return (
            ModelConfiguration(
                "WaveCloud", schema: cloudSchema,
                url: storeNames.url(for: .cloud, in: directory),
                cloudKitDatabase: cloudKitDatabase
            ),
            ModelConfiguration(
                "WaveLocal", schema: localSchema,
                url: storeNames.url(for: .local, in: directory),
                cloudKitDatabase: .none
            )
        )
    }
}
