import Foundation
import SwiftData
import SwiftUI
import os

// MARK: - Feed Manager

struct FeedRefreshBatchResult: Equatable {
    let total: Int
    let attempted: Int
    let succeeded: Int
    let failed: Int
    let failedFeedTitles: [String]
}

@MainActor
class FeedManager {
    private let modelContext: ModelContext
    private let parser = RSSParser()
    /// Folder + reordering CRUD lives in `FolderService` (Phase 1
    /// of the audit's `FeedManager` modularisation).
    private let folderService: FolderService
    /// Subscription pipeline (fetch + parse + autodiscover + persist
    /// + HTTPS migration) lives in `FeedSubscriptionService` (Phase 2).
    private let subscriptionService: FeedSubscriptionService
    /// Refresh pipeline (single-feed + parallel batch) lives in
    /// `FeedRefreshService` (Phase 3). FeedManager conforms to its
    /// delegate to keep ownership of the post-refresh side-effects
    /// (image prefetch, OG-image fallback, badge update, full-text
    /// extraction) that fan out further into the codebase.
    private let refreshService: FeedRefreshService
    /// Article full-text extraction orchestration lives in
    /// `ArticleFullTextService` (Phase 4). FeedManager forwards the
    /// public `extractFullContent(for:)` and the post-refresh
    /// `extractFullContentIfAvailable(for:)` calls through it.
    private let fullTextService: ArticleFullTextService
    /// Unread-count + read-state mutations live in
    /// `UnreadCountService` (Phase 5). FeedManager conforms to its
    /// delegate to keep ownership of badge refresh + reading-stats /
    /// reading-profile updates that fire on single-article markAsRead.
    private let unreadService: UnreadCountService
    /// Reading-stats + reading-profile orchestration lives in
    /// `ReadingStatsService` (Phase 6 — final). FeedManager calls
    /// into it from its UnreadCountService.Delegate impl so
    /// per-article stats only fire on the single-article markAsRead
    /// path (preserves current behaviour).
    private let readingStatsService: ReadingStatsService

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
        self.folderService = FolderService(modelContext: modelContext)
        self.subscriptionService = FeedSubscriptionService(modelContext: modelContext, parser: parser)
        self.refreshService = FeedRefreshService(modelContext: modelContext, parser: parser)
        self.fullTextService = ArticleFullTextService(modelContext: modelContext)
        self.unreadService = UnreadCountService(modelContext: modelContext)
        self.readingStatsService = ReadingStatsService(modelContext: modelContext)
        self.refreshService.setDelegate(self)
        self.unreadService.setDelegate(self)
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional.
    nonisolated deinit { }

    func updateBadge() {
        guard !Constants.Runtime.isRunningTests else { return }
        BadgeManager.shared.updateAppBadge(totalUnread: FeedLocalUnread.total(in: modelContext))
    }

    // MARK: - Unread Count (forwarded to UnreadCountService — Phase 5)

    @discardableResult
    func reconcileUnreadCount(for feed: RSSFeed) -> Bool {
        unreadService.reconcileUnreadCount(for: feed)
    }

    /// Returns the same URL switched to `https://` if it was `http://`,
    /// otherwise `nil`. Used to migrate legacy feed subscriptions
    /// stored with plain HTTP — required since ATS hardening blocks
    /// non-secure connections at the transport layer.
    /// Static forwarding wrapper: canonical implementation lives in
    /// `FeedSubscriptionService.upgradedToHTTPS`. Kept on
    /// `FeedManager` for back-compat with existing test references.
    static func upgradedToHTTPS(_ url: URL) -> URL? {
        FeedSubscriptionService.upgradedToHTTPS(url)
    }

    /// One-shot migration: scans every stored feed and upgrades any
    /// `http://` URL to `https://`. Forwarded to
    /// `FeedSubscriptionService` (Phase 2 of FeedManager modularisation).
    @discardableResult
    func migrateLegacyHTTPFeedsToHTTPS() -> Int {
        subscriptionService.migrateLegacyHTTPFeedsToHTTPS()
    }

    func forceResetUnreadCounter(for feed: RSSFeed, center: SaveFailureCenter? = nil) {
        unreadService.forceResetUnreadCounter(for: feed, center: center)
    }

    /// Public subscription entry point. Forwards the actual fetch +
    /// parse + autodiscover + persist flow to
    /// `FeedSubscriptionService.subscribe`, then drives the post-
    /// subscription side-effects that still live on FeedManager:
    /// favicon fetch (fire-and-forget) and article-image prefetch
    /// (awaited).
    func addFeed(url: URL, folder: Folder? = nil) async throws -> RSSFeed {
        let result = try await subscriptionService.subscribe(to: url, folder: folder)

        // Favicon fetch — fire-and-forget. We save unconditionally so
        // the faviconLastAttempt timestamp persists on failure, which
        // is what gates the 7-day retry cooldown. The ingest-time
        // cross-feed dedup that lived here in PR #7 now lives inside
        // `FeedSubscriptionService.subscribe(to:folder:)`, matching the
        // Release 2.0 module split.
        Task { [feed = result.feed, feedIconURL = result.feedIconURL] in
            let faviconFetcher = FaviconFetcher()
            let faviconURL = await faviconFetcher.fetchFavicon(for: feed, feedIconURL: feedIconURL)
            if let faviconURL { feed.faviconURL = faviconURL }
            modelContext.save(.background, "favicon")
        }

        // Article-image prefetch — awaited so images are ready by the
        // time the caller's UI re-queries.
        if !result.createdArticles.isEmpty {
            await prefetchArticleImages(result.createdArticles)
        }

        // In-app subscribe → donation for Shortcuts / Siri Suggestions.
        AppIntentDonation.donateAddFeed(url: result.feed.url, title: result.feed.title)

        return result.feed
    }

    func markAsRead(_ article: Article) throws {
        try unreadService.markAsRead(article)
    }

    @discardableResult
    func markAsReadBatch(_ articles: [Article]) throws -> Int {
        try unreadService.markAsReadBatch(articles)
    }

    func toggleStar(_ article: Article) throws {
        article.isStarred.toggle()
        try modelContext.save()
    }

    func toggleReadLater(_ article: Article) throws {
        article.isReadLater.toggle()
        try modelContext.save()
        // Donate only when saving for later — removing is not SaveArticleIntent.
        if article.isReadLater {
            AppIntentDonation.donateSaveArticle(
                articleID: article.id,
                title: article.title,
                feedName: feedTitle(for: article.feedID),
                isRead: article.isRead,
                link: article.url
            )
        }
    }

    /// Resolves a feed display title for intent donations (best-effort).
    private func feedTitle(for feedID: UUID?) -> String {
        guard let feedID else { return "" }
        var descriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate<RSSFeed> { $0.id == feedID }
        )
        descriptor.fetchLimit = 1
        return (try? modelContext.fetch(descriptor).first?.title) ?? ""
    }

    func markAllAsRead(feed: RSSFeed) async throws {
        try await unreadService.markAllAsRead(feed: feed)
    }

    /// Mark ALL unread articles across ALL feeds as read
    func markAllAsReadGlobal() throws {
        try unreadService.markAllAsReadGlobal()
    }

    /// Delete read articles older than the specified number of days (default: 30)
    /// Preserves starred, downloaded, and read-later articles
    func pruneOldArticles(olderThanDays days: Int = 30) throws {
        let cutoffDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> {
                $0.isRead && !$0.isStarred && !$0.isReadLater && !$0.isDownloaded && $0.publishedAt < cutoffDate
            }
        )
        let oldArticles = try modelContext.fetch(descriptor)

        for article in oldArticles {
            modelContext.delete(article)
        }

        try modelContext.save()
    }

    /// Public refresh entry point. Forwards to `FeedRefreshService`
    /// (Phase 3 of FeedManager modularisation); side-effects flow
    /// back through the `FeedRefreshService.Delegate` conformance
    /// at the bottom of this file.
    func refreshFeed(_ feed: RSSFeed) async throws {
        // Cross-feed dedup that lived inline here on PR #7 now lives
        // inside `FeedRefreshService.refreshFeed(_:)`, matching the
        // Release 2.0 module split.
        try await refreshService.refreshFeed(feed)
    }

    // MARK: - Background Extraction

    func extractArticlesInBackground(_ articleIDs: [PersistentIdentifier]) async {
        let maxConcurrent = Constants.Concurrency.maxArticleExtraction
        await withTaskGroup(of: Void.self) { group in
            var running = 0
            for articleID in articleIDs {
                if running >= maxConcurrent {
                    await group.next()
                    running -= 1
                }
                group.addTask { [weak self, articleID] in
                    await self?.fullTextService.extractFullContentIfAvailable(for: articleID)
                }
                running += 1
            }
        }
    }

    // MARK: - Image Prefetching

    /// FeedRefreshService.Delegate entry point — OG resolve then byte warm
    /// for newly ingested articles only.
    func prefetchArticleImages(_ articles: [Article]) async {
        _ = await resolveMissingOGImages(
            in: articles,
            ogLimit: Constants.Limits.maxOGImageArticles,
            excludingAttemptedIDs: []
        )
        await prefetchImageBytes(from: articles)
    }

    /// Fetch og:images for articles without images (no URLCache warm).
    /// - Returns: IDs selected for an OG attempt this call.
    @discardableResult
    func resolveMissingOGImages(
        in articles: [Article],
        ogLimit: Int = Constants.Limits.maxOGImageArticles,
        excludingAttemptedIDs: Set<UUID> = []
    ) async -> Set<UUID> {
        let missing = articles.compactMap { article -> ArticleOGImageBackfill.Candidate? in
            guard article.imageURL == nil else { return nil }
            return ArticleOGImageBackfill.Candidate(id: article.id, articleURL: article.url)
        }
        let selected = ArticleOGImageBackfill.select(
            from: missing,
            excluding: excludingAttemptedIDs,
            limit: ogLimit
        )
        let selectedIDs = Set(selected.map(\.id))

        if !selectedIDs.isEmpty {
            let toFetch = articles.filter { selectedIDs.contains($0.id) }
            await fetchOGImagesForArticles(toFetch)
        }

        return selectedIDs
    }

    /// Warm `URLCache` for article preview bytes (ingest/refresh only).
    private func prefetchImageBytes(from articles: [Article]) async {
        let imageURLs = articles.prefix(Constants.Limits.maxImagePrefetchArticles).compactMap { $0.imageURL }
        guard !imageURLs.isEmpty else { return }

        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .returnCacheDataElseLoad
        let session = URLSession(configuration: config)

        await withTaskGroup(of: Void.self) { group in
            var running = 0
            for url in imageURLs {
                if running >= Constants.Concurrency.maxImagePrefetch {
                    await group.next()
                    running -= 1
                }
                group.addTask {
                    var request = URLRequest(url: url)
                    request.cachePolicy = .returnCacheDataElseLoad
                    _ = try? await session.data(for: request)
                }
                running += 1
            }
        }
    }

    /// Fetch og:image URLs for articles that don't have images from RSS.
    private func fetchOGImagesForArticles(_ articles: [Article]) async {
        await withTaskGroup(of: (PersistentIdentifier, URL?).self) { group in
            var running = 0
            for article in articles {
                if running >= Constants.Concurrency.maxOGImageFetch {
                    if let result = await group.next() {
                        if let imageURL = result.1,
                           let article = modelContext.model(for: result.0) as? Article {
                            article.imageURL = imageURL
                        }
                    }
                    running -= 1
                }
                let articleID = article.persistentModelID
                let articleURL = article.url
                group.addTask {
                    let ogImage = await OGImageFetcher.fetchOGImage(from: articleURL)
                    return (articleID, ogImage)
                }
                running += 1
            }

            for await result in group {
                if let imageURL = result.1,
                   let article = modelContext.model(for: result.0) as? Article {
                    article.imageURL = imageURL
                }
            }
        }

        modelContext.save(.background, "image upgrade")
    }

    func refreshAllFeeds(feeds: [RSSFeed]) async throws {
        try await refreshService.refreshAllFeeds(feeds: feeds)
    }

    func refreshAllFeedsWithResult(feeds: [RSSFeed]) async -> FeedRefreshBatchResult {
        await refreshService.refreshAllFeedsWithResult(feeds: feeds)
    }

    func markAsUnread(_ article: Article) throws {
        try unreadService.markAsUnread(article)
    }

    // MARK: - Folder Management (forwarded to FolderService)

    func createFolder(name: String, colorHex: String) throws -> Folder {
        try folderService.createFolder(name: name, colorHex: colorHex)
    }

    func updateFolder(_ folder: Folder, name: String, colorHex: String) throws {
        try folderService.updateFolder(folder, name: name, colorHex: colorHex)
    }

    func deleteFolder(_ folder: Folder) throws {
        try folderService.deleteFolder(folder)
    }

    func assignFeedToFolder(_ feed: RSSFeed, folder: Folder?) throws {
        try folderService.assignFeedToFolder(feed, folder: folder)
    }

    func reorderFeed(_ draggedFeed: RSSFeed, relativeTo targetFeed: RSSFeed, within feedList: [RSSFeed]) throws {
        try folderService.reorderFeed(draggedFeed, relativeTo: targetFeed, within: feedList)
    }

    func reorderFolders(from source: IndexSet, to destination: Int, within folderList: [Folder]) throws {
        try folderService.reorderFolders(from: source, to: destination, within: folderList)
    }

    // MARK: - Article Extraction (forwarded to ArticleFullTextService)

    /// Public entry point. Forwards to `ArticleFullTextService`
    /// (Phase 4 of FeedManager modularisation). External callers
    /// (ReaderView "Get full article" action, etc.) keep using
    /// `feedManager.extractFullContent(for:)` unchanged.
    func extractFullContent(for article: Article) async throws {
        try await fullTextService.extractFullContent(for: article)
    }

}

// MARK: - FeedRefreshService.Delegate conformance

/// FeedManager keeps ownership of the post-refresh side-effects so
/// they can be reused outside the refresh path (image prefetch is
/// also called from `addFeed`; full-text extraction is called from
/// the article-detail UI). The refresh service routes through this
/// conformance instead of inlining them itself.
extension FeedManager: FeedRefreshService.Delegate {}

// MARK: - UnreadCountService.Delegate conformance

/// FeedManager keeps ownership of the per-article side-effects that
/// fire on single-article markAsRead: badge refresh + reading-stats
/// + reading-profile updates. After Phase 6 the actual stats /
/// profile work lives in `ReadingStatsService`; this conformance is
/// the seam that decides "do these fire at all from a given path".
extension FeedManager: UnreadCountService.Delegate {
    func didMarkArticleAsReadIndividually(_ article: Article) {
        readingStatsService.recordReadingStats(for: article)
        readingStatsService.updateReadingProfile(for: article)
    }
}

