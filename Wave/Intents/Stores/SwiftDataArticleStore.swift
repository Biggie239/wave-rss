import Foundation
import SwiftData

/// SwiftData-backed implementation of `ArticleStore` + `FeedStore` for
/// App Intents. Runs on its own background `@ModelActor` executor with a
/// private `ModelContext`, so intent handling never blocks the MainActor.
///
/// `@Model` objects never cross the actor boundary — every method returns
/// Sendable snapshots.
///
/// Conformances live in extensions below: attaching a `nonisolated`
/// protocol directly to the actor declaration would make the compiler
/// infer `nonisolated` onto the actor itself, which is an error.
@ModelActor
actor SwiftDataArticleStore {

    // MARK: - ArticleStore

    func unreadArticles(limit: Int) throws -> [ArticleSnapshot] {
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { !$0.isRead },
            sortBy: [SortDescriptor(\.publishedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        let titles = try feedTitlesByID()
        return try modelContext.fetch(descriptor).map { snapshot(for: $0, feedTitles: titles) }
    }

    func article(id: UUID) throws -> ArticleSnapshot? {
        guard let article = try fetchArticle(id: id) else { return nil }
        let feedName = try article.feedID.flatMap(fetchFeed(id:))?.title ?? ""
        return snapshot(for: article, feedName: feedName)
    }

    /// One fetch for many IDs — used by `ArticleEntityQuery.entities(for:)`.
    func articles(ids: [UUID]) throws -> [ArticleSnapshot] {
        guard !ids.isEmpty else { return [] }
        let idSet = Set(ids)
        let descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { idSet.contains($0.id) }
        )
        let titles = try feedTitlesByID()
        return try modelContext.fetch(descriptor).map { snapshot(for: $0, feedTitles: titles) }
    }

    func searchArticles(matching text: String, limit: Int) throws -> [ArticleSnapshot] {
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.title.localizedStandardContains(text) },
            sortBy: [SortDescriptor(\.publishedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        let titles = try feedTitlesByID()
        return try modelContext.fetch(descriptor).map { snapshot(for: $0, feedTitles: titles) }
    }

    func savedArticles(limit: Int) throws -> [ArticleSnapshot] {
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.isStarred || $0.isReadLater || $0.isDownloaded },
            sortBy: [SortDescriptor(\.publishedAt, order: .reverse)]
        )
        descriptor.fetchLimit = limit
        let titles = try feedTitlesByID()
        return try modelContext.fetch(descriptor).map { snapshot(for: $0, feedTitles: titles) }
    }

    /// Flips `Article.isRead` while keeping the denormalised
    /// local unread counter consistent.
    ///
    /// `UnreadCountService` (@MainActor) is the app's canonical write path
    /// for read-state flips, but it operates on live `Article` objects in
    /// its own MainActor context and triggers UI side-effects (badge,
    /// reading-stats delegate) that don't apply to intents. This actor
    /// therefore mirrors its accounting exactly — same already-in-state
    /// guard, same read-later auto-clear, same clamped counter math (see
    /// `UnreadCountService.markAsRead` / `markAsUnread`) — inside a single
    /// background-context transaction. Any behaviour change there must be
    /// reflected here.
    func setRead(_ isRead: Bool, id: UUID) throws {
        guard let article = try fetchArticle(id: id) else {
            throw ArticleStoreError.articleNotFound(id)
        }
        guard article.isRead != isRead else { return }

        article.isRead = isRead
        if isRead {
            // Match UnreadCountService.markAsRead: reading clears the
            // "read later" intent.
            article.isReadLater = false
            if let feedID = article.feedID {
                FeedLocalUnread.add(-1, for: feedID, in: modelContext)
            }
        } else if let feedID = article.feedID {
            FeedLocalUnread.add(1, for: feedID, in: modelContext)
        }
        try modelContext.save()
    }

    /// Counter-neutral: "read later" has no effect on `unreadCount`.
    func setReadLater(_ isReadLater: Bool, id: UUID) throws {
        guard let article = try fetchArticle(id: id) else {
            throw ArticleStoreError.articleNotFound(id)
        }
        guard article.isReadLater != isReadLater else { return }
        article.isReadLater = isReadLater
        try modelContext.save()
    }

    // MARK: - FeedStore

    func allFeeds() throws -> [FeedSnapshot] {
        let descriptor = FetchDescriptor<RSSFeed>(
            sortBy: [SortDescriptor(\.title, order: .forward)]
        )
        return try modelContext.fetch(descriptor).map { FeedSnapshot(id: $0.id, title: $0.title) }
    }

    func feeds(ids: [UUID]) throws -> [FeedSnapshot] {
        guard !ids.isEmpty else { return [] }
        let idSet = Set(ids)
        let descriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate<RSSFeed> { idSet.contains($0.id) },
            sortBy: [SortDescriptor(\.title, order: .forward)]
        )
        return try modelContext.fetch(descriptor).map { FeedSnapshot(id: $0.id, title: $0.title) }
    }

    /// Idempotent: returns the existing feed when one with the same URL is
    /// already subscribed, otherwise inserts a minimal `RSSFeed`.
    ///
    /// Mirrors `FeedSubscriptionService.subscribe`: `http://` URLs are
    /// upgraded to `https://` (ATS) before both the duplicate check and
    /// the insert, so an intent-added feed can never duplicate an
    /// app-subscribed one that differs only in scheme.
    func addFeed(url: URL) throws -> FeedSnapshot {
        let normalizedURL = FeedSubscriptionService.upgradedToHTTPS(url) ?? url
        // Feed counts are small (tens); comparing in memory avoids relying
        // on #Predicate support for URL equality.
        let existing = try modelContext.fetch(FetchDescriptor<RSSFeed>())
        if let match = existing.first(where: { $0.url == normalizedURL }) {
            return FeedSnapshot(id: match.id, title: match.title)
        }
        let feed = RSSFeed(title: normalizedURL.host() ?? normalizedURL.absoluteString, url: normalizedURL)
        modelContext.insert(feed)
        try modelContext.save()
        return FeedSnapshot(id: feed.id, title: feed.title)
    }

    // MARK: - Helpers

    private func fetchArticle(id: UUID) throws -> Article? {
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func fetchFeed(id: UUID) throws -> RSSFeed? {
        var descriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate<RSSFeed> { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    /// One fetch of all feeds per list call — building snapshots from this
    /// cache avoids a per-article feed point-fetch (N+1). Feed counts are
    /// small (tens), so materialising every title is cheap.
    private func feedTitlesByID() throws -> [UUID: String] {
        let feeds = try modelContext.fetch(FetchDescriptor<RSSFeed>())
        return Dictionary(feeds.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
    }

    private func snapshot(for article: Article, feedTitles: [UUID: String]) -> ArticleSnapshot {
        let feedName = article.feedID.flatMap { feedTitles[$0] } ?? ""
        return snapshot(for: article, feedName: feedName)
    }

    /// Articles deliberately have no SwiftData relationship to `RSSFeed`
    /// (project invariant) — the feed title is resolved via `Article.feedID`.
    private func snapshot(for article: Article, feedName: String) -> ArticleSnapshot {
        ArticleSnapshot(
            id: article.id,
            title: article.title,
            feedName: feedName,
            isRead: article.isRead,
            isReadLater: article.isReadLater,
            link: ArticleSnapshot.shareableLink(article.url)
        )
    }
}

extension SwiftDataArticleStore: ArticleStore { }
extension SwiftDataArticleStore: FeedStore { }
