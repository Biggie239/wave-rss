import Foundation

/// Read/write access to articles for App Intents. Implementations must be
/// safe to call from any isolation domain (intents run in the app process
/// but not necessarily on the MainActor).
nonisolated protocol ArticleStore: Sendable {
    func unreadArticles(limit: Int) async throws -> [ArticleSnapshot]
    func article(id: UUID) async throws -> ArticleSnapshot?
    /// Batched lookup for `EntityQuery.entities(for:)` — one round-trip, no N+1.
    func articles(ids: [UUID]) async throws -> [ArticleSnapshot]
    func searchArticles(matching text: String, limit: Int) async throws -> [ArticleSnapshot]
    /// Favourites, read later and downloads, newest first.
    func savedArticles(limit: Int) async throws -> [ArticleSnapshot]
    func setRead(_ isRead: Bool, id: UUID) async throws
    func setReadLater(_ isReadLater: Bool, id: UUID) async throws
}

/// Read/write access to feed subscriptions for App Intents.
nonisolated protocol FeedStore: Sendable {
    func allFeeds() async throws -> [FeedSnapshot]
    /// Batched lookup for `EntityQuery.entities(for:)` — avoids loading every feed.
    func feeds(ids: [UUID]) async throws -> [FeedSnapshot]
    func addFeed(url: URL) async throws -> FeedSnapshot
}

/// Immutable value-type projection of an `Article` that can safely cross
/// actor boundaries (the `@Model` object itself must never leave the store).
nonisolated struct ArticleSnapshot: Sendable, Identifiable, Equatable {
    let id: UUID
    let title: String
    let feedName: String
    let isRead: Bool
    let isReadLater: Bool
}

/// Immutable value-type projection of an `RSSFeed`.
nonisolated struct FeedSnapshot: Sendable, Identifiable, Equatable {
    let id: UUID
    let title: String
}

/// Errors surfaced to the intents layer.
nonisolated enum ArticleStoreError: Error, Equatable {
    case articleNotFound(UUID)
}
