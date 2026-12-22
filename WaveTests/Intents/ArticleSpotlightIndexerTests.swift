import Foundation
import Testing
@testable import Wave

private actor RecordingIndex {
    struct Failure: Error {}

    private(set) var indexedTitles: [String] = []
    private(set) var indexedFeedNames: [String] = []
    private(set) var replaceCount = 0
    private(set) var removeCount = 0
    private var failsNextRemoval: Bool

    init(failsNextRemoval: Bool = false) {
        self.failsNextRemoval = failsNextRemoval
    }

    func replaceAll(with entities: [ArticleEntity]) {
        replaceCount += 1
        indexedTitles = entities.map(\.title)
        indexedFeedNames = entities.map(\.feedName)
    }

    func removeAll() throws {
        if failsNextRemoval {
            failsNextRemoval = false
            throw Failure()
        }
        removeCount += 1
        indexedTitles = []
        indexedFeedNames = []
    }
}

extension RecordingIndex: SavedArticleIndex {}

private actor ScriptedStore {
    struct Failure: Error {}

    private var saved: [ArticleSnapshot]
    private let fails: Bool
    /// Runs inside the fetch, to change the settings mid-run.
    private let duringFetch: @Sendable () -> Void

    init(saved: [ArticleSnapshot] = [], fails: Bool = false, duringFetch: @escaping @Sendable () -> Void = {}) {
        self.saved = saved
        self.fails = fails
        self.duringFetch = duringFetch
    }

    func setSaved(_ saved: [ArticleSnapshot]) {
        self.saved = saved
    }
}

extension ScriptedStore: ArticleStore {
    func unreadArticles(limit: Int) throws -> [ArticleSnapshot] { [] }
    func article(id: UUID) throws -> ArticleSnapshot? { nil }
    func articles(ids: [UUID]) throws -> [ArticleSnapshot] { [] }
    func searchArticles(matching text: String, limit: Int) throws -> [ArticleSnapshot] { [] }
    func setRead(_ isRead: Bool, id: UUID) throws {}
    func setReadLater(_ isReadLater: Bool, id: UUID) throws {}

    func savedArticles(limit: Int) throws -> [ArticleSnapshot] {
        duringFetch()
        if fails { throw Failure() }
        return saved
    }
}

private final class RecordedSettings: SpotlightSettings, @unchecked Sendable {
    private let lock = NSLock()
    private var enabled: Bool
    private var cleanup: Bool

    init(isEnabled: Bool = true, needsCleanup: Bool = false) {
        enabled = isEnabled
        cleanup = needsCleanup
    }

    var isEnabled: Bool {
        get { lock.withLock { enabled } }
        set { lock.withLock { enabled = newValue } }
    }

    var needsCleanup: Bool {
        get { lock.withLock { cleanup } }
        set { lock.withLock { cleanup = newValue } }
    }
}

@Suite(.tags(.intents))
struct ArticleSpotlightIndexerTests {
    private let saved = ArticleSnapshot(id: UUID(), title: "Saved", feedName: "Feed", isRead: false, isReadLater: true)

    private func store() -> InMemoryArticleStore {
        InMemoryArticleStore(articles: [
            .init(title: "Saved", isReadLater: true),
            .init(title: "Not saved"),
        ])
    }

    @Test func indexesOnlySavedArticles() async {
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: store(), index: index, settings: RecordedSettings())

        await indexer.sync()

        #expect(await index.indexedTitles == ["Saved"])
    }

    @Test func unchangedArticlesAreNotIndexedAgain() async {
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: store(), index: index, settings: RecordedSettings())

        await indexer.sync()
        await indexer.sync()

        #expect(await index.replaceCount == 1)
    }

    @Test func aRenamedFeedIsIndexedAgain() async {
        let store = ScriptedStore(saved: [saved])
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: store, index: index, settings: RecordedSettings())
        await indexer.sync()

        await store.setSaved([
            ArticleSnapshot(id: saved.id, title: saved.title, feedName: "Renamed", isRead: false, isReadLater: true),
        ])
        await indexer.sync()

        #expect(await index.indexedFeedNames == ["Renamed"])
    }

    /// The entity carries the link, so a changed link is indexed again (B-107).
    @Test func aChangedLinkIsIndexedAgain() async {
        let store = ScriptedStore(saved: [saved])
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: store, index: index, settings: RecordedSettings())
        await indexer.sync()

        await store.setSaved([
            ArticleSnapshot(
                id: saved.id, title: saved.title, feedName: saved.feedName, isRead: false, isReadLater: true,
                link: URL(string: "https://example.com/moved")
            ),
        ])
        await indexer.sync()

        #expect(await index.replaceCount == 2)
    }

    @Test func switchingOffEmptiesTheIndex() async {
        let index = RecordingIndex()
        let settings = RecordedSettings()
        let indexer = ArticleSpotlightIndexer(store: store(), index: index, settings: settings)

        await indexer.sync()
        settings.isEnabled = false
        await indexer.sync()

        #expect(await index.indexedTitles.isEmpty)
    }

    @Test func switchingOnAgainRestoresTheIndex() async {
        let index = RecordingIndex()
        let settings = RecordedSettings()
        let indexer = ArticleSpotlightIndexer(store: store(), index: index, settings: settings)

        await indexer.sync()
        settings.isEnabled = false
        await indexer.sync()
        settings.isEnabled = true
        await indexer.sync()

        #expect(await index.indexedTitles == ["Saved"])
    }

    @Test func anOptOutDuringARunWins() async {
        let settings = RecordedSettings()
        let store = ScriptedStore(saved: [saved], duringFetch: { settings.isEnabled = false })
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: store, index: index, settings: settings)

        await indexer.sync()

        #expect(await index.replaceCount == 0)
        #expect(await index.indexedTitles.isEmpty)
    }

    @Test func anOldRequestCannotUndoAnOptOut() async {
        let settings = RecordedSettings(isEnabled: false)
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: ScriptedStore(saved: [saved]), index: index, settings: settings)

        await indexer.sync()

        #expect(await index.replaceCount == 0)
    }

    @Test func cleanupIsConfirmedBeforeTheMarkerClears() async {
        let settings = RecordedSettings(needsCleanup: true)
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: ScriptedStore(), index: index, settings: settings)

        await indexer.sync()

        #expect(await index.removeCount == 1)
        #expect(settings.needsCleanup == false)
    }

    @Test func aFailedCleanupStaysPendingAndIsRepeated() async {
        let settings = RecordedSettings(needsCleanup: true)
        let index = RecordingIndex(failsNextRemoval: true)
        let indexer = ArticleSpotlightIndexer(store: ScriptedStore(saved: [saved]), index: index, settings: settings)

        await indexer.sync()
        #expect(settings.needsCleanup)
        #expect(await index.replaceCount == 0)

        await indexer.sync()
        #expect(settings.needsCleanup == false)
        #expect(await index.removeCount == 1)
    }

    @Test func aFailedReadLeavesTheIndexAlone() async {
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(store: ScriptedStore(fails: true), index: index, settings: RecordedSettings())

        await indexer.sync()

        #expect(await index.replaceCount == 0)
    }

    @Test func isolatedLaunchLeavesIndexAndCleanupMarkerUntouched() async {
        let settings = RecordedSettings(isEnabled: true, needsCleanup: true)
        let index = RecordingIndex()
        let indexer = ArticleSpotlightIndexer(
            store: ScriptedStore(saved: [saved]),
            index: index,
            settings: settings,
            isIsolatedLaunch: { true }
        )

        await indexer.sync()

        #expect(await index.replaceCount == 0)
        #expect(await index.removeCount == 0)
        #expect(settings.needsCleanup)
    }

    @MainActor
    @Test func openingAnArticleRoutesWithoutTranslation() {
        let center = IntentRouteCenter()
        let id = UUID()

        OpenArticleIntent.route(articleID: id, center: center)

        #expect(center.pendingArticleRoute == ArticleRoute(articleID: id, translate: false))
    }

    @MainActor
    @Test func finishingClearsAnOpenRoute() throws {
        let center = IntentRouteCenter()
        OpenArticleIntent.route(articleID: UUID(), center: center)
        let route = try #require(center.pendingArticleRoute)

        center.finishOpenRoute(route)

        #expect(center.pendingArticleRoute == nil)
    }

    @MainActor
    @Test func finishingKeepsATranslationRouteForTheReader() throws {
        let center = IntentRouteCenter()
        TranslateArticleIntent.route(articleID: UUID(), center: center)
        let route = try #require(center.pendingArticleRoute)

        center.finishOpenRoute(route)

        #expect(center.pendingArticleRoute == route)
    }
}
