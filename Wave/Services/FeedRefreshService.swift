import Foundation
import SwiftData
import os
import os.signpost

/// Refresh-flow extract from `FeedManager` — Phase 3 of the audit's
/// modularisation roadmap (after `FolderService` + `FeedSubscriptionService`).
/// Owns the **fetch → parse → dedup → persist** pipeline for refreshing
/// existing subscriptions, plus the parallel batch refresh that drives
/// pull-to-refresh, scheduled background refresh, and the manual
/// "refresh all" toolbar action.
///
/// Side-effects that fan out from a refresh — image prefetching,
/// full-text extraction, OG-image fallback, badge updates, unread-
/// count reconciliation — live elsewhere (most still on `FeedManager`).
/// The service receives them through `FeedRefreshDelegate` so that:
/// 1. The service stays focused on the refresh shape (network → DOM
///    diff → persist) without growing into a god object again.
/// 2. The delegate pattern stays SwiftUI-test-friendly: a stub
///    delegate can record the side-effect calls in unit tests.
/// 3. There's no retain cycle between FeedManager (owns the service)
///    and the service (holds `weak var delegate`).
@MainActor
final class FeedRefreshService {

    // MARK: - Delegate

    /// Side-effects the refresh pipeline triggers but doesn't own.
    /// FeedManager conforms; tests can pass a stub.
    @MainActor
    protocol Delegate: AnyObject {
        /// Recompute the local unread counter from the actual stored
        /// articles. Called via `defer` so it runs even when the
        /// network/parse step throws.
        @discardableResult
        func reconcileUnreadCount(for feed: RSSFeed) -> Bool
        /// Update the iOS app-icon badge after a refresh modifies
        /// unread state.
        func updateBadge()
        /// Fetch og:image for articles missing imageURL, then warm
        /// URLCache for all article images.
        func prefetchArticleImages(_ articles: [Article]) async
        /// Spawn background full-text extraction for new articles
        /// when the parent feed has `autoExtractFullContent` enabled.
        func extractArticlesInBackground(_ articleIDs: [PersistentIdentifier]) async
    }

    // MARK: - Dependencies

    private let modelContext: ModelContext
    private let parser: RSSParser
    private let urlSession: URLSession
    private weak var delegate: Delegate?

    init(
        modelContext: ModelContext,
        parser: RSSParser = RSSParser(),
        urlSession: URLSession = HTTPSEnforcingURLSession.shared,
        delegate: Delegate? = nil
    ) {
        self.modelContext = modelContext
        self.parser = parser
        self.urlSession = urlSession
        self.delegate = delegate
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional.
    nonisolated deinit { }

    /// Two-phase initialization helper. Use when the delegate is the
    /// owning object and can't be passed into `init` because of the
    /// `self`-not-yet-available problem.
    func setDelegate(_ delegate: Delegate?) {
        self.delegate = delegate
    }

    // MARK: - Single-feed refresh

    /// Refreshes a single subscribed feed: fetches the latest XML,
    /// reconciles parsed articles against the local store by GUID,
    /// inserts only new ones, persists redirect-resolved URL, kicks
    /// off post-refresh side-effects via the delegate.
    ///
    /// Always reconciles the unread counter via `defer` even when the
    /// network/parse step throws — keeps the badge accurate during
    /// transient failures.
    ///
    /// `existingKeysSnapshot` lets the parallel batch entry
    /// (`refreshAllFeedsWithResult`) build the cross-feed
    /// `ArticleDedupKey` set **once** and share it across every
    /// concurrent `refreshFeed` call instead of each one running its
    /// own full-Article-table scan (which under
    /// `maxFeedRefresh = 10` was spiking to 10 parallel scans + blob
    /// materialisations — PR #17, P1 Finding 3). Single-feed callers
    /// pass nil and get a slimmer fallback fetch (only guid/url/title
    /// columns) so blobs don't load.
    func refreshFeed(_ feed: RSSFeed, existingKeysSnapshot: Set<String>? = nil) async throws {
        let signpostID = PerformanceSignpost.signposter.makeSignpostID()
        let signpostState = PerformanceSignpost.signposter.beginInterval("RefreshFeedDedup", id: signpostID)
        defer { PerformanceSignpost.signposter.endInterval("RefreshFeedDedup", signpostState) }

        defer { _ = delegate?.reconcileUnreadCount(for: feed) }

        // ATS hardening blocks plain HTTP. Auto-upgrade legacy feed
        // URLs in-place so subscriptions added on older builds keep
        // working. Persisted on the feed model so subsequent refreshes
        // hit the secure URL directly.
        if let upgraded = FeedSubscriptionService.upgradedToHTTPS(feed.url), upgraded != feed.url {
            Logger.feed.info("Upgrading feed URL to HTTPS for \(feed.title, privacy: .public): \(feed.url.absoluteString, privacy: .public) → \(upgraded.absoluteString, privacy: .public)")
            feed.url = upgraded
            modelContext.save(.background, "feed refresh")
        }

        let (data, response) = try await urlSession.data(from: feed.url)
        let feedData = try await parser.parseOffMain(data: data, feedURL: feed.url)

        feed.title = feedData.title
        feed.siteURL = feedData.siteURL ?? feed.siteURL
        feed.feedDescription = feedData.description ?? feed.feedDescription
        feed.lastFetchDate = Date()

        // Persist redirected final URL so subsequent refreshes hit it
        // directly. Catches FeedBurner chains (`feeds.feedburner.com/X`
        // → publisher endpoint) and path-renames (TechRadar `/rss` →
        // `/feeds.xml`). Only update when the redirect resolved to a
        // different HTTPS URL.
        if let finalURL = response.url,
           finalURL != feed.url,
           finalURL.scheme?.lowercased() == "https" {
            Logger.feed.info("Persisting redirect target for \(feed.title, privacy: .public): \(feed.url.absoluteString, privacy: .public) → \(finalURL.absoluteString, privacy: .public)")
            feed.url = finalURL
        }

        let feedID = feed.id
        let existingArticles = try modelContext.fetch(
            FetchDescriptor<Article>(predicate: #Predicate { $0.feedID == feedID })
        )
        let existingGUIDs = Set(existingArticles.map { $0.guid })

        // Cross-feed dedup (PR #7). Two ARD feeds (Tagesschau,
        // Sportschau) sometimes republish the same item with the same
        // GUID; a feed-scoped GUID check would still create a second
        // Article row whose read-state can't be synchronised with the
        // first. Pre-filter the parsed list against every article's
        // canonical `ArticleDedupKey` before the feed-scoped GUID
        // check (which remains as defense-in-depth and to keep the
        // pure `makeNewArticles` contract its tests pin).
        //
        // Batch callers pass a pre-built snapshot via
        // `existingKeysSnapshot` so the full-table scan only runs
        // once per refresh batch instead of once per concurrent feed
        // (PR #17, P1 Finding 3). Single-feed callers fall back to a
        // local fetch — but with `propertiesToFetch = [guid, url,
        // title]` so blob columns (fullContent up to ~100 KB each)
        // no longer materialise just to compute the key set.
        let existingKeys: Set<String>
        if let existingKeysSnapshot {
            existingKeys = existingKeysSnapshot
        } else {
            var keyDescriptor = FetchDescriptor<Article>()
            keyDescriptor.propertiesToFetch = [\Article.guid, \Article.url, \Article.title]
            let allExisting = (try? modelContext.fetch(keyDescriptor)) ?? []
            existingKeys = Set(allExisting.map {
                ArticleDedupKey.key(guid: $0.guid, url: $0.url, title: $0.title)
            })
        }
        let crossFeedFiltered = feedData.articles.filter { articleData in
            let key = ArticleDedupKey.key(
                guid: articleData.guid,
                url: articleData.url,
                title: articleData.title
            )
            return !existingKeys.contains(key)
        }

        let newArticles = Self.makeNewArticles(
            from: crossFeedFiltered,
            existingGUIDs: existingGUIDs,
            feedID: feed.id
        )
        for article in newArticles {
            modelContext.insert(article)
        }

        FeedLocalUnread.add(newArticles.count, for: feed.id, in: modelContext)
        try modelContext.save()
        delegate?.updateBadge()

        // Post-refresh side-effects run after the save so the UI sees
        // the new articles immediately even if these tasks take a beat.
        if !newArticles.isEmpty {
            await delegate?.prefetchArticleImages(newArticles)
        }

        if feed.autoExtractFullContent && !newArticles.isEmpty {
            let articleIDs: [PersistentIdentifier] = newArticles.map { $0.persistentModelID }
            await delegate?.extractArticlesInBackground(articleIDs)
        }

        // Retry favicon if missing. FaviconFetcher itself enforces a
        // weekly cooldown; we save unconditionally so faviconLastAttempt
        // persists on failure.
        if feed.faviconURL == nil {
            Task { [feed, modelContext, feedIconURL = feedData.iconURL] in
                let faviconFetcher = FaviconFetcher()
                let faviconURL = await faviconFetcher.fetchFavicon(for: feed, feedIconURL: feedIconURL)
                if let faviconURL { feed.faviconURL = faviconURL }
                modelContext.save(.background, "feed refresh")
            }
        }
    }

    // MARK: - Batch refresh

    /// Throwing wrapper for the rare caller that just wants to fire
    /// the batch and ignore the per-feed metrics.
    func refreshAllFeeds(feeds: [RSSFeed]) async throws {
        _ = await refreshAllFeedsWithResult(feeds: feeds)
    }

    /// Parallel batch refresh capped at `Constants.Concurrency.maxFeedRefresh`.
    /// Returns success / failure counts plus the titles of feeds that
    /// failed so the UI can surface a precise banner instead of a
    /// generic "refresh failed".
    func refreshAllFeedsWithResult(feeds: [RSSFeed]) async -> FeedRefreshBatchResult {
        let feedUUIDs = feeds.map(\.id)
        let feedTitlesByID = Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0.title) })
        let maxConcurrent = Constants.Concurrency.maxFeedRefresh
        var attempted = 0
        var succeeded = 0
        var failedFeedTitles: [String] = []

        // Build the cross-feed dedup key set ONCE for the entire batch
        // (PR #17, P1 Finding 3). Per-feed `refreshFeed` calls reuse
        // this snapshot instead of each running their own full-table
        // scan — under `maxFeedRefresh = 10` the legacy code was
        // spiking to 10 parallel scans + blob loads. `propertiesToFetch`
        // keeps the scan slim (no fullContent blobs).
        //
        // Staleness window: a feed refreshed early in this batch
        // inserts articles whose keys aren't in `batchExistingKeys`
        // — but those articles carry the early-refreshed feed's
        // `feedID`, so they'd only matter to a *later* feed in the
        // same batch republishing the same canonical key. This is
        // the same race the legacy 10-parallel-scans implementation
        // already had. Same-feed re-republishes inside one batch
        // are still caught by the feed-scoped `existingGUIDs` check
        // inside `refreshFeed`.
        var keyDescriptor = FetchDescriptor<Article>()
        keyDescriptor.propertiesToFetch = [\Article.guid, \Article.url, \Article.title]
        let allExisting = (try? modelContext.fetch(keyDescriptor)) ?? []
        let batchExistingKeys = Set(allExisting.map {
            ArticleDedupKey.key(guid: $0.guid, url: $0.url, title: $0.title)
        })

        await withTaskGroup(of: (UUID, Bool).self) { group in
            var running = 0
            for feedUUID in feedUUIDs {
                if running >= maxConcurrent {
                    if let result = await group.next() {
                        attempted += 1
                        if result.1 {
                            succeeded += 1
                        } else {
                            failedFeedTitles.append(feedTitlesByID[result.0] ?? "Unknown Feed")
                        }
                    }
                    running -= 1
                }
                group.addTask { [weak self] in
                    let didSucceed = await self?.refreshFeedByUUID(feedUUID, existingKeysSnapshot: batchExistingKeys) ?? false
                    return (feedUUID, didSucceed)
                }
                running += 1
            }

            for await result in group {
                attempted += 1
                if result.1 {
                    succeeded += 1
                } else {
                    failedFeedTitles.append(feedTitlesByID[result.0] ?? "Unknown Feed")
                }
            }
        }

        return FeedRefreshBatchResult(
            total: feeds.count,
            attempted: attempted,
            succeeded: succeeded,
            failed: failedFeedTitles.count,
            failedFeedTitles: failedFeedTitles
        )
    }

    private func refreshFeedByUUID(_ uuid: UUID, existingKeysSnapshot: Set<String>?) async -> Bool {
        let targetID = uuid
        var descriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate { $0.id == targetID }
        )
        descriptor.fetchLimit = 1
        guard let feed = try? modelContext.fetch(descriptor).first else {
            return false
        }
        do {
            try await refreshFeed(feed, existingKeysSnapshot: existingKeysSnapshot)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Pure helpers (testable)

    /// Filters parsed `ArticleData` against existing GUIDs and
    /// constructs the `Article` rows to insert. Pure transformation —
    /// no SwiftData fetch, no main-actor state. Hoisted out so the
    /// dedup contract can be unit-tested without standing up a
    /// network mock.
    nonisolated static func makeNewArticles(
        from parsed: [ArticleData],
        existingGUIDs: Set<String>,
        feedID: UUID
    ) -> [Article] {
        var newArticles: [Article] = []
        newArticles.reserveCapacity(parsed.count)
        for articleData in parsed {
            guard !existingGUIDs.contains(articleData.guid) else { continue }
            let article = Article(
                guid: articleData.guid,
                title: articleData.title,
                author: articleData.author,
                publishedAt: articleData.publishedAt,
                url: articleData.url,
                summary: articleData.summary,
                contentEncoded: articleData.contentEncoded,
                feedID: feedID
            )
            article.imageURL = articleData.imageURL
            newArticles.append(article)
        }
        return newArticles
    }
}
