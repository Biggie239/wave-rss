import AppIntents
import CoreSpotlight
import Foundation
import OSLog

/// Where saved articles go. Separated so tests never touch the system index.
nonisolated protocol SavedArticleIndex: Sendable {
    func replaceAll(with entities: [ArticleEntity]) async throws
    func removeAll() async throws
}

nonisolated struct SystemSavedArticleIndex: SavedArticleIndex {
    func replaceAll(with entities: [ArticleEntity]) async throws {
        try await removeAll()
        guard !entities.isEmpty else { return }
        try await CSSearchableIndex.default().indexAppEntities(entities)
    }

    func removeAll() async throws {
        try await CSSearchableIndex.default().deleteAppEntities(ofType: ArticleEntity.self)
    }
}

/// What the indexer must honour, read inside each run so an old request can
/// never outlive a later opt-out.
nonisolated protocol SpotlightSettings: Sendable {
    var isEnabled: Bool { get }
    /// Survives a relaunch, so a wipe is not done until Spotlight confirms it.
    var needsCleanup: Bool { get nonmutating set }
}

nonisolated struct StandardSpotlightSettings: SpotlightSettings {
    var isEnabled: Bool {
        UserDefaults.standard.object(forKey: Constants.UserDefaultsKeys.spotlightSavedArticles) as? Bool ?? true
    }

    var needsCleanup: Bool {
        get { UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.spotlightCleanupPending) }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: Constants.UserDefaultsKeys.spotlightCleanupPending) }
    }
}

/// Keeps Spotlight equal to the saved articles: favourites, read later and
/// downloads. Saved flags change on many paths, so this compares the whole
/// set when the app becomes active or goes to the background instead of
/// hooking each path. A newly saved article therefore appears after leaving
/// the app. The index stays on the device.
actor ArticleSpotlightIndexer {
    static let shared = ArticleSpotlightIndexer(
        store: CurrentContainerArticleStore(),
        index: SystemSavedArticleIndex(),
        settings: StandardSpotlightSettings()
    )

    /// Far above a normal saved list; the system search is not an archive.
    static let limit = 2000

    /// The fields Spotlight shows and searches.
    private struct IndexedContent: Hashable {
        let id: UUID
        let title: String
        let feedName: String
        let link: URL?
    }

    private let store: any ArticleStore
    private let index: any SavedArticleIndex
    private let settings: any SpotlightSettings
    private let isIsolatedLaunch: @Sendable () -> Bool
    private var indexedContent: Set<IndexedContent>?
    private var lastRun: Task<Void, Never>?

    init(
        store: any ArticleStore,
        index: any SavedArticleIndex,
        settings: any SpotlightSettings,
        isIsolatedLaunch: @escaping @Sendable () -> Bool = {
            #if DEBUG
            UITestLaunchOptions.isIsolatedInMemoryLaunch()
            #else
            false
            #endif
        }
    ) {
        self.store = store
        self.index = index
        self.settings = settings
        self.isIsolatedLaunch = isIsolatedLaunch
    }

    /// Runs one at a time, so switching the feature off cannot be overtaken
    /// by a run still indexing.
    func sync() async {
        let previous = lastRun
        let task = Task {
            await previous?.value
            await run()
        }
        lastRun = task
        await task.value
    }

    private func run() async {
        guard !isIsolatedLaunch() else { return }
        do {
            if settings.needsCleanup {
                try await index.removeAll()
                indexedContent = []
                settings.needsCleanup = false
            }
            guard settings.isEnabled else { return try await emptyIndex() }
            let saved = try await store.savedArticles(limit: Self.limit)
            // The fetch suspends, so the opt-out may have happened meanwhile.
            guard settings.isEnabled else { return try await emptyIndex() }
            let content = Set(saved.map {
                IndexedContent(id: $0.id, title: $0.title, feedName: $0.feedName, link: $0.link)
            })
            guard content != indexedContent else { return }
            try await index.replaceAll(with: saved.map(ArticleEntity.init))
            indexedContent = content
        } catch {
            indexedContent = nil
            Logger.intents.error("Spotlight update failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func emptyIndex() async throws {
        guard indexedContent != [] else { return }
        try await index.removeAll()
        indexedContent = []
    }
}

extension ArticleSpotlightIndexer {
    nonisolated static func requestSync() {
        guard !Constants.Runtime.isRunningTests else { return }
        #if DEBUG
        guard !UITestLaunchOptions.isIsolatedInMemoryLaunch() else { return }
        #endif
        Task { await shared.sync() }
    }

    /// Records the cleanup before returning. A run that fails or never
    /// happens is repeated on the next sync, also after a relaunch.
    nonisolated static func requestRemoval() {
        guard !Constants.Runtime.isRunningTests else { return }
        #if DEBUG
        guard !UITestLaunchOptions.isIsolatedInMemoryLaunch() else { return }
        #endif
        StandardSpotlightSettings().needsCleanup = true
        requestSync()
    }
}
