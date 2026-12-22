import Testing
import Foundation
import SwiftData
@testable import Wave

@Suite(.tags(.intents))
@MainActor
struct ArticleStoreTests {


    // MARK: - Fake: InMemoryArticleStore

    @Test func fakeUnreadArticlesFiltersReadRespectsLimitAndSortsNewestFirst() async throws {
        let now = Date()
        let oldest = InMemoryArticleStore.SeededArticle(title: "Oldest", publishedAt: now.addingTimeInterval(-300))
        let middle = InMemoryArticleStore.SeededArticle(title: "Middle", publishedAt: now.addingTimeInterval(-200))
        let newest = InMemoryArticleStore.SeededArticle(title: "Newest", publishedAt: now.addingTimeInterval(-100))
        let read = InMemoryArticleStore.SeededArticle(title: "Already read", publishedAt: now, isRead: true)
        let store = InMemoryArticleStore(articles: [oldest, read, newest, middle])

        let unread = try await store.unreadArticles(limit: 2)

        #expect(unread.map(\.title) == ["Newest", "Middle"])
    }

    @Test func fakeSetReadMutatesStateAndClearsReadLater() async throws {
        let seed = InMemoryArticleStore.SeededArticle(title: "Article", isRead: false, isReadLater: true)
        let store = InMemoryArticleStore(articles: [seed])

        try await store.setRead(true, id: seed.id)

        let snapshot = try await store.article(id: seed.id)
        #expect(snapshot?.isRead == true)
        #expect(snapshot?.isReadLater == false)
    }

    @Test func fakeSetReadLaterMutatesState() async throws {
        let seed = InMemoryArticleStore.SeededArticle(title: "Article")
        let store = InMemoryArticleStore(articles: [seed])

        try await store.setReadLater(true, id: seed.id)

        let snapshot = try await store.article(id: seed.id)
        #expect(snapshot?.isReadLater == true)
    }

    @Test func fakeSetReadUnknownIDThrows() async {
        let store = InMemoryArticleStore()
        let unknownID = UUID()

        do {
            try await store.setRead(true, id: unknownID)
            Issue.record("Expected articleNotFound")
        } catch let error as ArticleStoreError {
            #expect(error == .articleNotFound(unknownID))
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    @Test func fakeSearchMatchesCaseInsensitively() async throws {
        let swift = InMemoryArticleStore.SeededArticle(title: "Swift Concurrency Deep Dive")
        let other = InMemoryArticleStore.SeededArticle(title: "Gardening Tips")
        let store = InMemoryArticleStore(articles: [swift, other])

        let results = try await store.searchArticles(matching: "swift", limit: 25)

        #expect(results.map(\.id) == [swift.id])
    }

    @Test func fakeSearchRespectsLimit() async throws {
        let now = Date()
        let older = InMemoryArticleStore.SeededArticle(title: "Swift one", publishedAt: now.addingTimeInterval(-200))
        let newer = InMemoryArticleStore.SeededArticle(title: "Swift two", publishedAt: now.addingTimeInterval(-100))
        let store = InMemoryArticleStore(articles: [older, newer])

        let results = try await store.searchArticles(matching: "swift", limit: 1)

        #expect(results.map(\.id) == [newer.id])
    }

    @Test func fakeAddFeedIsIdempotent() async throws {
        let store = InMemoryArticleStore()
        let url = try #require(URL(string: "https://example.com/feed.xml"))

        let first = try await store.addFeed(url: url)
        let second = try await store.addFeed(url: url)

        #expect(first == second)
        let feeds = try await store.allFeeds()
        #expect(feeds.count == 1)
    }

    @Test func fakeAddFeedDeduplicatesAgainstSeededFeeds() async throws {
        let url = try #require(URL(string: "https://example.com/feed.xml"))
        let seeded = InMemoryArticleStore.SeededFeed(title: "Example Feed", url: url)
        let store = InMemoryArticleStore(feeds: [seeded])

        let snapshot = try await store.addFeed(url: url)

        #expect(snapshot.id == seeded.id)
        let feeds = try await store.allFeeds()
        #expect(feeds.count == 1)
    }

    // MARK: - Real SwiftData: SwiftDataArticleStore

    private func makeInMemoryContainer() throws -> ModelContainer {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self])
        let config = TestStores.configuration()
        return try ModelContainer(for: schema, configurations: [config])
    }

    /// Seeds 1 feed + 3 articles (2 unread, 1 read), feed counter = 2.
    /// Returns the container plus the seeded IDs.
    private func seedCorpus() throws -> (container: ModelContainer, feedID: UUID, newestUnreadID: UUID, olderUnreadID: UUID, readID: UUID) {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)

        let feedURL = try #require(URL(string: "https://example.com/feed.xml"))
        let feed = RSSFeed(title: "Example Feed", url: feedURL)
        context.insert(feed)
        FeedLocalUnread.set(2, for: feed.id, in: context)

        let now = Date()
        func makeArticle(title: String, age: TimeInterval, isRead: Bool) throws -> Article {
            let article = Article(
                guid: UUID().uuidString,
                title: title,
                publishedAt: now.addingTimeInterval(-age),
                url: try #require(URL(string: "https://example.com/\(UUID().uuidString)")),
                feedID: feed.id
            )
            article.isRead = isRead
            context.insert(article)
            return article
        }

        let newestUnread = try makeArticle(title: "Newest unread", age: 100, isRead: false)
        let olderUnread = try makeArticle(title: "Older unread", age: 200, isRead: false)
        let read = try makeArticle(title: "Already read", age: 50, isRead: true)
        try context.save()

        return (container, feed.id, newestUnread.id, olderUnread.id, read.id)
    }

    private func unreadCount(for feedID: UUID, in container: ModelContainer) -> Int {
        FeedLocalUnread.count(for: feedID, in: ModelContext(container))
    }

    @Test func swiftDataUnreadArticlesFiltersSortsAndResolvesFeedName() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        let unread = try await store.unreadArticles(limit: 10)

        #expect(unread.map(\.id) == [seeded.newestUnreadID, seeded.olderUnreadID])
        #expect(unread.map(\.feedName) == ["Example Feed", "Example Feed"])
        #expect(unread.allSatisfy { !$0.isRead })
    }

    @Test func swiftDataUnreadArticlesRespectsLimit() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        let unread = try await store.unreadArticles(limit: 1)

        #expect(unread.map(\.id) == [seeded.newestUnreadID])
    }

    @Test func swiftDataArticlesIdsBatchesAndSkipsUnknown() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)
        let unknown = UUID()

        let snapshots = try await store.articles(
            ids: [seeded.readID, unknown, seeded.newestUnreadID]
        )

        #expect(Set(snapshots.map(\.id)) == Set([seeded.readID, seeded.newestUnreadID]))
        #expect(snapshots.allSatisfy { $0.feedName == "Example Feed" })
    }

    /// Siri passes the article on by its web link (B-107).
    @Test func swiftDataSnapshotsCarryTheArticleLink() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        let snapshots = try await store.articles(ids: [seeded.newestUnreadID])

        let link = try #require(snapshots.first?.link)
        #expect(link.host() == "example.com")
    }

    @Test func swiftDataFeedsIdsBatchesAndSkipsUnknown() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        let snapshots = try await store.feeds(ids: [seeded.feedID, UUID()])

        #expect(snapshots.map(\.id) == [seeded.feedID])
        #expect(snapshots.first?.title == "Example Feed")
    }

    @Test func swiftDataSetReadKeepsFeedUnreadCountConsistent() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        try await store.setRead(true, id: seeded.newestUnreadID)

        let snapshot = try await store.article(id: seeded.newestUnreadID)
        #expect(snapshot?.isRead == true)
        #expect(unreadCount(for: seeded.feedID, in: seeded.container) == 1)

        // Marking the already-read article must not double-decrement.
        try await store.setRead(true, id: seeded.readID)
        #expect(unreadCount(for: seeded.feedID, in: seeded.container) == 1)
    }

    @Test func swiftDataSetUnreadIncrementsFeedUnreadCount() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        try await store.setRead(false, id: seeded.readID)

        #expect(unreadCount(for: seeded.feedID, in: seeded.container) == 3)
    }

    @Test func swiftDataSetReadLaterMutatesWithoutTouchingCounter() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        try await store.setReadLater(true, id: seeded.olderUnreadID)

        let snapshot = try await store.article(id: seeded.olderUnreadID)
        #expect(snapshot?.isReadLater == true)
        #expect(unreadCount(for: seeded.feedID, in: seeded.container) == 2)
    }

    @Test func swiftDataSearchMatchesCaseInsensitively() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        let results = try await store.searchArticles(matching: "NEWEST", limit: 25)

        #expect(results.map(\.id) == [seeded.newestUnreadID])
    }

    @Test func swiftDataSearchRespectsLimit() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)

        // "unread" matches both unread articles; newest wins under limit 1.
        let results = try await store.searchArticles(matching: "unread", limit: 1)

        #expect(results.map(\.id) == [seeded.newestUnreadID])
    }

    @Test func swiftDataAddFeedIsIdempotent() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)
        let url = try #require(URL(string: "https://example.com/feed.xml"))

        let snapshot = try await store.addFeed(url: url)

        #expect(snapshot.id == seeded.feedID)
        let feeds = try await store.allFeeds()
        #expect(feeds.count == 1)
    }

    @Test func swiftDataAddFeedInsertsNewFeed() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)
        let url = try #require(URL(string: "https://other.example.org/rss"))

        let snapshot = try await store.addFeed(url: url)

        #expect(snapshot.title == "other.example.org")
        let feeds = try await store.allFeeds()
        #expect(feeds.count == 2)
    }

    @Test func swiftDataAddFeedUpgradesHTTPAndDeduplicatesAgainstHTTPS() async throws {
        let seeded = try seedCorpus()
        let store = SwiftDataArticleStore(modelContainer: seeded.container)
        let httpURL = try #require(URL(string: "http://news.example.de/feed"))
        let httpsURL = try #require(URL(string: "https://news.example.de/feed"))

        let first = try await store.addFeed(url: httpURL)
        let second = try await store.addFeed(url: httpsURL)

        #expect(first == second)
        // Seed feed + one new feed — the http:// variant must not create a duplicate.
        let feeds = try await store.allFeeds()
        #expect(feeds.count == 2)
    }
}
