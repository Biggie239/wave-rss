import Foundation
@testable import Wave

/// Test fake for `ArticleStore` + `FeedStore`. Holds seeded value-type
/// records and mutates them in place — no SwiftData involved.
///
/// Conformances live in extensions below: attaching a `nonisolated`
/// protocol directly to the actor declaration would make the compiler
/// infer `nonisolated` onto the actor itself, which is an error.
actor InMemoryArticleStore {

    /// Seed record carrying the fields the protocols need beyond the
    /// snapshot itself (sort key + read-later flag).
    struct SeededArticle {
        let id: UUID
        let title: String
        let feedName: String
        let publishedAt: Date
        var isRead: Bool
        var isReadLater: Bool
        var isStarred = false

        init(
            id: UUID = UUID(),
            title: String,
            feedName: String = "",
            publishedAt: Date = Date(),
            isRead: Bool = false,
            isReadLater: Bool = false
        ) {
            self.id = id
            self.title = title
            self.feedName = feedName
            self.publishedAt = publishedAt
            self.isRead = isRead
            self.isReadLater = isReadLater
        }

        var snapshot: ArticleSnapshot {
            ArticleSnapshot(id: id, title: title, feedName: feedName, isRead: isRead, isReadLater: isReadLater)
        }
    }

    /// Seed record for a feed subscription.
    struct SeededFeed {
        let id: UUID
        let title: String
        let url: URL

        init(id: UUID = UUID(), title: String, url: URL) {
            self.id = id
            self.title = title
            self.url = url
        }
    }

    private var articles: [SeededArticle]
    private var feeds: [FeedSnapshot]
    private var feedURLs: [URL: UUID]

    /// How many times `articles(ids:)` / `feeds(ids:)` ran — used to assert
    /// entity queries batch instead of N+1 single lookups.
    private(set) var articlesBatchCallCount = 0
    private(set) var feedsBatchCallCount = 0

    /// When non-nil every mutating call (`setRead`, `setReadLater`, `addFeed`)
    /// throws this error before performing any work, letting tests verify that
    /// the intent layer surfaces the correct `IntentsError` variant.
    ///
    /// Set via `setErrorToThrow(_:)` — a method is required because actors do
    /// not allow direct stored-property mutation from outside the actor.
    private var errorToThrow: Error?

    /// Configures the store to throw `error` on the next (and every subsequent)
    /// mutating call. Pass `nil` to clear the override.
    func setErrorToThrow(_ error: Error?) {
        errorToThrow = error
    }

    /// - Parameters:
    ///   - articles: Articles seeded into the store.
    ///   - feeds: Feed subscriptions seeded into the store.
    ///     The `feedURLs` index is built from these so that `addFeed(url:)`
    ///     correctly deduplicates against pre-existing subscriptions.
    init(articles: [SeededArticle] = [], feeds: [SeededFeed] = []) {
        self.articles = articles
        self.feeds = feeds.map { FeedSnapshot(id: $0.id, title: $0.title) }
        self.feedURLs = Dictionary(uniqueKeysWithValues: feeds.map { ($0.url, $0.id) })
    }

    // MARK: - ArticleStore

    func unreadArticles(limit: Int) throws -> [ArticleSnapshot] {
        Array(
            articles
                .filter { !$0.isRead }
                .sorted { $0.publishedAt > $1.publishedAt }
                .prefix(limit)
        ).map(\.snapshot)
    }

    func article(id: UUID) throws -> ArticleSnapshot? {
        articles.first { $0.id == id }?.snapshot
    }

    func articles(ids: [UUID]) throws -> [ArticleSnapshot] {
        articlesBatchCallCount += 1
        guard !ids.isEmpty else { return [] }
        let idSet = Set(ids)
        return articles.filter { idSet.contains($0.id) }.map(\.snapshot)
    }

    func searchArticles(matching text: String, limit: Int) throws -> [ArticleSnapshot] {
        Array(
            articles
                .filter { $0.title.localizedStandardContains(text) }
                .sorted { $0.publishedAt > $1.publishedAt }
                .prefix(limit)
        ).map(\.snapshot)
    }

    func savedArticles(limit: Int) throws -> [ArticleSnapshot] {
        Array(
            articles
                .filter { $0.isReadLater || $0.isStarred }
                .sorted { $0.publishedAt > $1.publishedAt }
                .prefix(limit)
        ).map(\.snapshot)
    }

    func setRead(_ isRead: Bool, id: UUID) throws {
        if let forced = errorToThrow { throw forced }
        guard let index = articles.firstIndex(where: { $0.id == id }) else {
            throw ArticleStoreError.articleNotFound(id)
        }
        articles[index].isRead = isRead
        if isRead {
            // Mirror UnreadCountService.markAsRead / SwiftDataArticleStore.setRead:
            // reading clears the "read later" intent.
            articles[index].isReadLater = false
        }
    }

    func setReadLater(_ isReadLater: Bool, id: UUID) throws {
        if let forced = errorToThrow { throw forced }
        guard let index = articles.firstIndex(where: { $0.id == id }) else {
            throw ArticleStoreError.articleNotFound(id)
        }
        articles[index].isReadLater = isReadLater
    }

    // MARK: - FeedStore

    func allFeeds() throws -> [FeedSnapshot] {
        feeds
    }

    func feeds(ids: [UUID]) throws -> [FeedSnapshot] {
        feedsBatchCallCount += 1
        guard !ids.isEmpty else { return [] }
        let idSet = Set(ids)
        return feeds.filter { idSet.contains($0.id) }
    }

    func addFeed(url: URL) throws -> FeedSnapshot {
        if let forced = errorToThrow { throw forced }
        if let existingID = feedURLs[url],
           let existing = feeds.first(where: { $0.id == existingID }) {
            return existing
        }
        let snapshot = FeedSnapshot(id: UUID(), title: url.host() ?? url.absoluteString)
        feeds.append(snapshot)
        feedURLs[url] = snapshot.id
        return snapshot
    }
}

extension InMemoryArticleStore: ArticleStore { }
extension InMemoryArticleStore: FeedStore { }
