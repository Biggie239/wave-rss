import Foundation
import SwiftData
import os

/// Unread-count + read-state mutations extracted from `FeedManager`
/// — Phase 5 of the audit's modularisation roadmap (after
/// FolderService / FeedSubscriptionService / FeedRefreshService /
/// ArticleFullTextService).
///
/// Owns the canonical write path for `Article.isRead` flips and the
/// resulting local `FeedLocalState.unreadCount` accounting:
/// - Single-article `markAsRead` / `markAsUnread`
/// - Batch `markAsReadBatch` (used by directional swipe-actions)
/// - Per-feed `markAllAsRead`
/// - App-wide `markAllAsReadGlobal`
/// - Counter self-healing (`reconcileUnreadCount`) and the user-
///   visible escape hatch (`forceResetUnreadCounter`)
///
/// Side-effects that aren't strictly counter-bookkeeping (badge
/// refresh, per-article reading-stats / reading-profile updates)
/// stay on `FeedManager` and are surfaced via
/// `UnreadCountService.Delegate`. This keeps Phase 6's potential
/// ReadingStatsService extraction independently doable without
/// re-touching this file.
@MainActor
final class UnreadCountService {

    // MARK: - Delegate

    /// Side-effects the unread pipeline triggers but doesn't own.
    /// FeedManager conforms; the existing implementations of the
    /// methods stay where they are.
    @MainActor
    protocol Delegate: AnyObject {
        /// Refresh the iOS app-icon badge after an unread state
        /// change. Implementation routes through `BadgeManager.shared`.
        func updateBadge()
        /// Called once per article that transitions unread→read in
        /// the **single-article** `markAsRead` path only — current
        /// behaviour is that batch / mark-all paths don't update
        /// reading-stats per article. Preserved 1:1 by the
        /// extraction; if we ever want batch / mark-all to also
        /// update stats, that's a behaviour change for a future
        /// commit, not this refactor.
        func didMarkArticleAsReadIndividually(_ article: Article)
    }

    // MARK: - Dependencies

    private let modelContext: ModelContext
    private weak var delegate: Delegate?

    init(modelContext: ModelContext, delegate: Delegate? = nil) {
        self.modelContext = modelContext
        self.delegate = delegate
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional.
    nonisolated deinit { }

    /// Two-phase initialization helper for the case where the
    /// delegate is the owning object and can't be passed into
    /// `init` because of `self`-not-yet-available.
    func setDelegate(_ delegate: Delegate?) {
        self.delegate = delegate
    }

    // MARK: - Counter reconciliation

    /// Recompute the local unread counter from the actual `Article`
    /// records. Persists if the denormalised counter has drifted
    /// from the underlying truth (orphan articles, missed
    /// decrement on `markAsRead`, CloudKit-merge race, …).
    /// Cheap — uses `fetchCount(_:)` so SwiftData runs a single
    /// SQL `COUNT` without materialising any `Article` objects.
    ///
    /// Returns `true` when the counter was actually corrected,
    /// `false` when it already matched.
    @discardableResult
    func reconcileUnreadCount(for feed: RSSFeed) -> Bool {
        let feedID = feed.id
        let descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { !$0.isRead && $0.feedID == feedID }
        )

        let actual: Int
        do {
            actual = try modelContext.fetchCount(descriptor)
        } catch {
            // Don't silently mask a fetchCount failure — log loudly
            // so the cause shows up in Console.app instead of
            // leaving a stuck counter with no diagnostic trail.
            Logger.feed.error("reconcileUnreadCount fetchCount failed for \(feed.title, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return false
        }

        let current = FeedLocalUnread.count(for: feedID, in: modelContext)
        Logger.feed.info("reconcileUnreadCount for \(feed.title, privacy: .public): counter=\(current, privacy: .public) actual=\(actual, privacy: .public)")
        guard actual != current else { return false }

        FeedLocalUnread.set(actual, for: feedID, in: modelContext)
        do {
            try modelContext.save()
        } catch {
            Logger.feed.error("reconcileUnreadCount save failed for \(feed.title, privacy: .public): \(error.localizedDescription, privacy: .public)")
            return false
        }
        return true
    }

    /// Force the counter to zero AND mark every unread article in the
    /// feed as read. User-visible escape hatch from the feed-detail
    /// "more" menu — the user intent is "I am done with this feed,
    /// don't show me any unread for it anymore". Previously this only
    /// zeroed the denormalised counter, which produced silent drift
    /// between the local unread counter and the actual unread `Article`
    /// rows. After PR #18 the Home unread aggregation trusts the
    /// counter — so any drift here would make Home undercount until
    /// the next mark-as-read interaction or refresh reconcile.
    /// Marking the articles read makes the two stores agree.
    /// A manual reset the person chose, so a failed save is shown in their
    /// window (`center`) (B-076).
    func forceResetUnreadCounter(for feed: RSSFeed, center: SaveFailureCenter? = nil) {
        let feedID = feed.id
        let unreadDescriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { !$0.isRead && $0.feedID == feedID }
        )
        let unreadArticles = (try? modelContext.fetch(unreadDescriptor)) ?? []
        let current = FeedLocalUnread.count(for: feedID, in: modelContext)
        Logger.feed.info("forceResetUnreadCounter for \(feed.title, privacy: .public): \(current, privacy: .public) → 0, marking \(unreadArticles.count, privacy: .public) articles read")
        for article in unreadArticles {
            article.isRead = true
            // Match markAsRead semantics: completing a force-reset
            // also clears the "read later" intent on those articles.
            article.isReadLater = false
        }
        FeedLocalUnread.set(0, for: feedID, in: modelContext)
        modelContext.save(.userAction, "reset unread counter", center: center)
        delegate?.updateBadge()
    }

    // MARK: - Single-article state
    // NOTE: markAsRead / markAsUnread semantics below are mirrored by
    // `SwiftDataArticleStore.setRead` (App Intents path). Keep both in sync.

    func markAsRead(_ article: Article) throws {
        guard !article.isRead else { return }

        let feed = article.feedID.flatMap { fetchFeed(by: $0) }
        article.isRead = true
        // Auto-clear from "Später lesen" when marked as read — the
        // user is done with it.
        article.isReadLater = false
        if let feed {
            FeedLocalUnread.add(-1, for: feed.id, in: modelContext)
        }
        try modelContext.save()
        delegate?.updateBadge()
        delegate?.didMarkArticleAsReadIndividually(article)

        // Teach Siri Suggestions about in-app mark-as-read (not auto-donated).
        let feedName = feed?.title ?? ""
        AppIntentDonation.donateMarkAsRead(
            articleID: article.id,
            title: article.title,
            feedName: feedName,
            link: article.url
        )
    }

    func markAsUnread(_ article: Article) throws {
        guard article.isRead else { return }

        let feed = article.feedID.flatMap { fetchFeed(by: $0) }
        article.isRead = false
        if let feed {
            FeedLocalUnread.add(1, for: feed.id, in: modelContext)
        }
        try modelContext.save()
        delegate?.updateBadge()
    }

    // MARK: - Batch

    /// Mark every supplied article as read in one save. Returns the
    /// count of articles that actually transitioned (already-read
    /// inputs don't count). Per-feed counter deltas are coalesced
    /// to avoid N partial saves when the batch spans many feeds.
    @discardableResult
    func markAsReadBatch(_ articles: [Article]) throws -> Int {
        guard !articles.isEmpty else { return 0 }

        var readDeltasByFeedID: [UUID: Int] = [:]
        var changedCount = 0

        for article in articles where !article.isRead {
            article.isRead = true
            article.isReadLater = false
            changedCount += 1
            if let feedID = article.feedID {
                readDeltasByFeedID[feedID, default: 0] += 1
            }
        }

        guard changedCount > 0 else { return 0 }

        for (feedID, delta) in readDeltasByFeedID {
            FeedLocalUnread.add(-delta, for: feedID, in: modelContext)
        }

        try modelContext.save()
        delegate?.updateBadge()
        return changedCount
    }

    // MARK: - Delete

    /// Delete an article and keep the parent feed's denormalised
    /// `unreadCount` in sync. Decrements by 1 if the article was
    /// unread; no-op on counter otherwise. Issues one save by default.
    ///
    /// Exists because view-layer call sites historically did
    /// `modelContext.delete(article)` directly, which leaves the
    /// denormalised counter stale until the next refresh reconciles.
    /// HomeView's per-feed aggregation (PR #18) trusts the counter,
    /// so the stale window became user-visible overcounting after
    /// a delete of an unread article.
    ///
    /// Pass `save: false` when the caller needs to coalesce this
    /// delete with additional mutations into a single transaction
    /// (e.g. delete-feed-with-articles flows that also delete the
    /// parent feed). The caller is then responsible for the final
    /// `modelContext.save()` and any post-save side-effects (the
    /// badge refresh is also suppressed in that case — badge
    /// accuracy is tied to the commit, no point pinging before
    /// the durable write).
    func deleteArticle(_ article: Article, save: Bool = true) throws {
        if !article.isRead, let feedID = article.feedID {
            FeedLocalUnread.add(-1, for: feedID, in: modelContext)
        }
        modelContext.delete(article)
        if save {
            try modelContext.save()
            delegate?.updateBadge()
        }
    }

    /// Batch variant of `deleteArticle` — coalesces per-feed unread
    /// deltas into a single save. Returns the count of articles
    /// passed in (which were all deleted, regardless of read state).
    ///
    /// Pass `save: false` to leave the persist + badge refresh to the
    /// caller — required for multi-mutation transactions (e.g. the
    /// delete-feed-with-articles flow). Default keeps the historical
    /// single-call behaviour for sites that only ever delete articles.
    @discardableResult
    func deleteArticlesBatch(_ articles: [Article], save: Bool = true) throws -> Int {
        guard !articles.isEmpty else { return 0 }

        var unreadDeltasByFeedID: [UUID: Int] = [:]
        for article in articles where !article.isRead {
            if let feedID = article.feedID {
                unreadDeltasByFeedID[feedID, default: 0] += 1
            }
        }
        for (feedID, delta) in unreadDeltasByFeedID {
            FeedLocalUnread.add(-delta, for: feedID, in: modelContext)
        }
        for article in articles {
            modelContext.delete(article)
        }
        if save {
            try modelContext.save()
            delegate?.updateBadge()
        }
        return articles.count
    }

    // MARK: - Per-feed mark-all

    func markAllAsRead(feed: RSSFeed) async throws {
        let feedID = feed.id
        let articles = try modelContext.fetch(
            FetchDescriptor<Article>(predicate: #Predicate { $0.feedID == feedID })
        )
        guard !articles.isEmpty else { return }

        for article in articles where !article.isRead {
            article.isRead = true
            article.isReadLater = false
        }
        FeedLocalUnread.set(0, for: feedID, in: modelContext)
        try modelContext.save()
        delegate?.updateBadge()
    }

    // MARK: - App-wide mark-all

    /// Marks every unread article across every feed as read and
    /// resets every feed's counter to zero. Used by the global
    /// "Mark all as read" toolbar action.
    func markAllAsReadGlobal() throws {
        let descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { !$0.isRead }
        )
        let unreadArticles = try modelContext.fetch(descriptor)

        for article in unreadArticles {
            article.isRead = true
            article.isReadLater = false
        }

        try FeedLocalUnread.resetAll(in: modelContext)

        try modelContext.save()
        delegate?.updateBadge()
    }

    // MARK: - Helpers

    private func fetchFeed(by id: UUID) -> RSSFeed? {
        var descriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate<RSSFeed> { $0.id == id }
        )
        descriptor.fetchLimit = 1
        return try? modelContext.fetch(descriptor).first
    }
}
