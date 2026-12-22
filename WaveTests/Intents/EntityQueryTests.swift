import Testing
import Foundation
@testable import Wave

/// Tests for App Intents entity-query logic.
///
/// Tests go through the static helpers on `ArticleEntityQuery` /
/// `FeedEntityQuery` with an `InMemoryArticleStore`, bypassing
/// `AppDependencyManager`. This approach is taken because:
///
/// 1. `@Dependency` is a property-wrapper backed by
///    `AppDependencyManager.shared`; overriding the wrapped value from
///    outside the struct requires either re-registering in the shared
///    manager (which has global side-effects across test cases) or a
///    separate manager instance, neither of which is practical here.
///
/// 2. The static helpers carry 100 % of the query logic — the query
///    structs are thin shells that forward to them. Testing the helpers
///    with an injected store gives full coverage without any framework
///    coupling.
///
/// `CurrentContainerArticleStore` resolution is *not* tested against
/// `ModelContainerFactory.current` here because:
/// - `reloadCurrent()` rebuilds the real on-disk/CloudKit container,
///    which would mutate global state in tests.
/// - The resolution pattern (read factory on MainActor → wrap in
///    `SwiftDataArticleStore`) is a one-liner that duplicates no
///    interesting logic beyond what `SwiftDataArticleStore` itself tests.
@Suite(.tags(.intents))
@MainActor
struct EntityQueryTests {


    // MARK: - Seed helpers

    private func makeArticleStore(
        articles: [InMemoryArticleStore.SeededArticle] = [],
        feeds: [InMemoryArticleStore.SeededFeed] = []
    ) -> InMemoryArticleStore {
        InMemoryArticleStore(articles: articles, feeds: feeds)
    }

    // MARK: - ArticleEntity mapping

    @Test func articleEntityMapsSnapshotFields() {
        let snapshot = ArticleSnapshot(
            id: UUID(),
            title: "Swift Concurrency",
            feedName: "Swift Blog",
            isRead: true,
            isReadLater: false
        )
        let entity = ArticleEntity(snapshot)

        #expect(entity.id == snapshot.id)
        #expect(entity.title == "Swift Concurrency")
        #expect(entity.feedName == "Swift Blog")
        #expect(entity.isRead)
        #expect(!entity.isReadLater)
    }

    /// Siri reads "Saved for Later" to tell saved articles apart (B-075).
    @Test func articleEntityCarriesTheReadLaterFlag() {
        let snapshot = ArticleSnapshot(
            id: UUID(),
            title: "Later",
            feedName: "Blog",
            isRead: false,
            isReadLater: true
        )

        #expect(ArticleEntity(snapshot).isReadLater)
    }

    // MARK: - ArticleEntityQuery.resolveEntities

    @Test func resolveEntitiesReturnsMatchingArticles() async throws {
        let a1 = InMemoryArticleStore.SeededArticle(title: "Article A")
        let a2 = InMemoryArticleStore.SeededArticle(title: "Article B")
        let store = makeArticleStore(articles: [a1, a2])

        let result = try await ArticleEntityQuery.resolveEntities(for: [a1.id], store: store)

        #expect(result.map(\.id) == [a1.id])
        #expect(result.map(\.title) == ["Article A"])
    }

    @Test func resolveEntitiesSkipsUnknownIDs() async throws {
        let a1 = InMemoryArticleStore.SeededArticle(title: "Known")
        let store = makeArticleStore(articles: [a1])
        let unknownID = UUID()

        let result = try await ArticleEntityQuery.resolveEntities(for: [a1.id, unknownID], store: store)

        #expect(result.map(\.id) == [a1.id])
    }

    @Test func resolveEntitiesReturnsEmptyForEmptyInput() async throws {
        let store = makeArticleStore()

        let result = try await ArticleEntityQuery.resolveEntities(for: [], store: store)

        #expect(result.isEmpty)
    }

    @Test func resolveEntitiesBatchesLookups() async throws {
        let a1 = InMemoryArticleStore.SeededArticle(title: "One")
        let a2 = InMemoryArticleStore.SeededArticle(title: "Two")
        let a3 = InMemoryArticleStore.SeededArticle(title: "Three")
        let store = makeArticleStore(articles: [a1, a2, a3])

        let result = try await ArticleEntityQuery.resolveEntities(
            for: [a2.id, a1.id, UUID()],
            store: store
        )

        #expect(result.map(\.id) == [a2.id, a1.id])
        let batchCalls = await store.articlesBatchCallCount
        #expect(batchCalls == 1)
    }

    // MARK: - ArticleEntityQuery.matchEntities

    @Test func matchEntitiesFindsArticlesByTitleSubstring() async throws {
        let swift = InMemoryArticleStore.SeededArticle(title: "Swift Concurrency Guide")
        let other = InMemoryArticleStore.SeededArticle(title: "Gardening in Summer")
        let store = makeArticleStore(articles: [swift, other])

        let results = try await ArticleEntityQuery.matchEntities(matching: "swift", store: store)

        #expect(results.map(\.id) == [swift.id])
    }

    @Test func matchEntitiesReturnsNothingForEmptyOrWhitespaceQuery() async throws {
        let article = InMemoryArticleStore.SeededArticle(title: "Swift Concurrency Guide")
        let store = makeArticleStore(articles: [article])

        // An empty pattern would match everything via
        // localizedStandardContains — the helper must guard against it
        // (Siri sends empty strings during voice disambiguation).
        let empty = try await ArticleEntityQuery.matchEntities(matching: "", store: store)
        let whitespace = try await ArticleEntityQuery.matchEntities(matching: "  \n", store: store)

        #expect(empty.isEmpty)
        #expect(whitespace.isEmpty)
    }

    @Test func matchEntitiesIsCaseInsensitive() async throws {
        let article = InMemoryArticleStore.SeededArticle(title: "WWDC Highlights")
        let store = makeArticleStore(articles: [article])

        let results = try await ArticleEntityQuery.matchEntities(matching: "wwdc", store: store)

        #expect(results.isEmpty == false)
    }

    @Test func matchEntitiesReturnsResultsInDescendingPublishOrder() async throws {
        let now = Date()
        let a1 = InMemoryArticleStore.SeededArticle(title: "Swift one", publishedAt: now.addingTimeInterval(-200))
        let a2 = InMemoryArticleStore.SeededArticle(title: "Swift two", publishedAt: now.addingTimeInterval(-100))
        let a3 = InMemoryArticleStore.SeededArticle(title: "Swift three", publishedAt: now.addingTimeInterval(-300))
        let store = makeArticleStore(articles: [a1, a2, a3])

        // matchEntities passes limit: 25, so all three matches return.
        // Verify results are ordered most-recent first.
        let results = try await ArticleEntityQuery.matchEntities(matching: "swift", store: store)

        #expect(results.map(\.id) == [a2.id, a1.id, a3.id])
    }

    // MARK: - ArticleEntityQuery.suggestEntities

    @Test func suggestEntitiesReturnsOnlyUnreadArticles() async throws {
        let unread = InMemoryArticleStore.SeededArticle(title: "Unread", isRead: false)
        let read   = InMemoryArticleStore.SeededArticle(title: "Read", isRead: true)
        let store  = makeArticleStore(articles: [unread, read])

        let results = try await ArticleEntityQuery.suggestEntities(store: store)

        #expect(results.map(\.id) == [unread.id])
        #expect(results.allSatisfy { !$0.isRead })
    }

    @Test func suggestEntitiesRespectsLimit() async throws {
        let now = Date()
        let articles: [InMemoryArticleStore.SeededArticle] = (0..<15).map { i in
            InMemoryArticleStore.SeededArticle(
                title: "Article \(i)",
                publishedAt: now.addingTimeInterval(Double(-i) * 60),
                isRead: false
            )
        }
        let store = makeArticleStore(articles: articles)

        let results = try await ArticleEntityQuery.suggestEntities(store: store)

        // suggestEntities passes limit: 10 to unreadArticles.
        #expect(results.count <= 10)
    }

    // MARK: - FeedEntity mapping

    @Test func feedEntityMapsSnapshotFields() {
        let snapshot = FeedSnapshot(id: UUID(), title: "Hacker News")
        let entity = FeedEntity(snapshot)

        #expect(entity.id == snapshot.id)
        #expect(entity.title == "Hacker News")
    }

    // MARK: - FeedEntityQuery.resolveEntities

    @Test func feedResolveEntitiesReturnsMatchingFeeds() async throws {
        let feedURL = URL(string: "https://example.com/feed")!
        let f1 = InMemoryArticleStore.SeededFeed(title: "Feed A", url: feedURL)
        let f2 = InMemoryArticleStore.SeededFeed(
            title: "Feed B",
            url: URL(string: "https://other.example.com/rss")!
        )
        let store = makeArticleStore(feeds: [f1, f2])

        let result = try await FeedEntityQuery.resolveEntities(for: [f1.id], store: store)

        #expect(result.map(\.id) == [f1.id])
        #expect(result.map(\.title) == ["Feed A"])
    }

    @Test func feedResolveEntitiesSkipsUnknownIDs() async throws {
        let f1 = InMemoryArticleStore.SeededFeed(
            title: "Known",
            url: URL(string: "https://example.com/feed")!
        )
        let store = makeArticleStore(feeds: [f1])
        let unknownID = UUID()

        let result = try await FeedEntityQuery.resolveEntities(for: [f1.id, unknownID], store: store)

        #expect(result.map(\.id) == [f1.id])
    }

    @Test func feedResolveEntitiesBatchesLookups() async throws {
        let f1 = InMemoryArticleStore.SeededFeed(
            title: "Feed A",
            url: URL(string: "https://a.example.com/rss")!
        )
        let f2 = InMemoryArticleStore.SeededFeed(
            title: "Feed B",
            url: URL(string: "https://b.example.com/rss")!
        )
        let store = makeArticleStore(feeds: [f1, f2])

        let result = try await FeedEntityQuery.resolveEntities(for: [f2.id, f1.id], store: store)

        #expect(result.map(\.id) == [f2.id, f1.id])
        let batchCalls = await store.feedsBatchCallCount
        #expect(batchCalls == 1)
    }

    // MARK: - FeedEntityQuery.suggestEntities

    @Test func feedSuggestEntitiesReturnsAllFeeds() async throws {
        let f1 = InMemoryArticleStore.SeededFeed(
            title: "TechCrunch",
            url: URL(string: "https://tc.example.com/rss")!
        )
        let f2 = InMemoryArticleStore.SeededFeed(
            title: "Daring Fireball",
            url: URL(string: "https://df.example.com/rss")!
        )
        let store = makeArticleStore(feeds: [f1, f2])

        let result = try await FeedEntityQuery.suggestEntities(store: store)

        #expect(Set(result.map(\.id)) == Set([f1.id, f2.id]))
    }
}
