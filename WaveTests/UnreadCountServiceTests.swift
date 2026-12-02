import Testing
import Foundation
import SwiftData
@testable import Wave

/// Unit tests for `UnreadCountService` — Phase 5 of FeedManager
/// modularisation. Covers the unread-counter mechanics + read-state
/// mutations against an in-memory ModelContext, with a stub delegate
/// recording side-effect calls so we lock the badge / per-article
/// callbacks into the contract.
@MainActor
struct UnreadCountServiceTests {

    // MARK: - Stub delegate

    private final class StubDelegate: UnreadCountService.Delegate {
        var badgeUpdateCount = 0
        var didMarkArticleAsReadIndividuallyCalls: [UUID] = []

        func updateBadge() {
            badgeUpdateCount += 1
        }

        func didMarkArticleAsReadIndividually(_ article: Article) {
            didMarkArticleAsReadIndividuallyCalls.append(article.id)
        }
    }

    // MARK: - Fixtures

    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func makeFeed(_ ctx: ModelContext, title: String = "Test Feed", unreadCount: Int = 0) -> RSSFeed {
        let feed = RSSFeed(title: title, url: URL(string: "https://example.com/\(title)")!)
        ctx.insert(feed)
        FeedLocalUnread.set(unreadCount, for: feed.id, in: ctx)
        return feed
    }

    @discardableResult
    private func makeArticle(
        _ ctx: ModelContext,
        feed: RSSFeed,
        isRead: Bool = false,
        isReadLater: Bool = false
    ) -> Article {
        let article = Article(
            guid: UUID().uuidString,
            title: "T",
            publishedAt: Date(),
            url: URL(string: "https://example.com/\(UUID().uuidString)")!,
            feedID: feed.id
        )
        article.isRead = isRead
        article.isReadLater = isReadLater
        ctx.insert(article)
        return article
    }

    private func makeService(_ ctx: ModelContext) -> (UnreadCountService, StubDelegate) {
        let delegate = StubDelegate()
        let service = UnreadCountService(modelContext: ctx, delegate: delegate)
        return (service, delegate)
    }

    // MARK: - reconcileUnreadCount

    @Test func reconcileFixesOverCounter() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 5)
        // Only 2 actual unread articles — counter is over-reporting.
        makeArticle(ctx, feed: feed, isRead: false)
        makeArticle(ctx, feed: feed, isRead: false)
        makeArticle(ctx, feed: feed, isRead: true)
        try ctx.save()

        let didFix = service.reconcileUnreadCount(for: feed)

        #expect(didFix)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 2)
    }

    @Test func reconcileFixesUnderCounter() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 0)
        // 3 actual unread but counter says 0 — under-counting.
        makeArticle(ctx, feed: feed, isRead: false)
        makeArticle(ctx, feed: feed, isRead: false)
        makeArticle(ctx, feed: feed, isRead: false)
        try ctx.save()

        let didFix = service.reconcileUnreadCount(for: feed)

        #expect(didFix)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 3)
    }

    @Test func reconcileNoOpWhenAlreadyConsistent() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 2)
        makeArticle(ctx, feed: feed, isRead: false)
        makeArticle(ctx, feed: feed, isRead: false)
        try ctx.save()

        let didFix = service.reconcileUnreadCount(for: feed)

        #expect(didFix == false)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 2)
    }

    @Test func reconcileIgnoresOtherFeeds() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let feedA = makeFeed(ctx, title: "A", unreadCount: 0)
        let feedB = makeFeed(ctx, title: "B", unreadCount: 0)
        // 2 unread on feedA, 5 unread on feedB — reconcile A only.
        makeArticle(ctx, feed: feedA, isRead: false)
        makeArticle(ctx, feed: feedA, isRead: false)
        for _ in 0..<5 { makeArticle(ctx, feed: feedB, isRead: false) }
        try ctx.save()

        _ = service.reconcileUnreadCount(for: feedA)

        #expect(FeedLocalUnread.count(for: feedA.id, in: ctx) == 2)
        #expect(FeedLocalUnread.count(for: feedB.id, in: ctx) == 0)
    }

    // MARK: - forceResetUnreadCounter

    @Test func forceResetSetsCounterToZeroAndUpdatesBadge() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 99)
        try ctx.save()

        service.forceResetUnreadCounter(for: feed)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 0)
        #expect(delegate.badgeUpdateCount == 1)
    }

    /// Pin: forceReset must also mark all unread articles of the feed
    /// as read, otherwise PR #18's Home aggregation (which trusts the
    /// denormalised counter) would undercount until next reconcile.
    @Test func forceResetMarksAllUnreadArticlesAsRead() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 3)
        let a = makeArticle(ctx, feed: feed, isRead: false)
        let b = makeArticle(ctx, feed: feed, isRead: false, isReadLater: true)
        let c = makeArticle(ctx, feed: feed, isRead: false)
        let alreadyRead = makeArticle(ctx, feed: feed, isRead: true)
        try ctx.save()

        service.forceResetUnreadCounter(for: feed)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 0)
        #expect(a.isRead)
        #expect(b.isRead)
        #expect(b.isReadLater == false)
        #expect(c.isRead)
        #expect(alreadyRead.isRead)
    }

    /// Pin: forceReset only touches articles of the targeted feed —
    /// other feeds' unread articles stay unread.
    @Test func forceResetDoesNotMarkOtherFeedsArticlesAsRead() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let target = makeFeed(ctx, unreadCount: 2)
        let other = makeFeed(ctx, unreadCount: 2)
        let targetUnread = makeArticle(ctx, feed: target, isRead: false)
        let otherUnread = makeArticle(ctx, feed: other, isRead: false)
        try ctx.save()

        service.forceResetUnreadCounter(for: target)

        #expect(targetUnread.isRead)
        #expect(otherUnread.isRead == false)
        #expect(FeedLocalUnread.count(for: target.id, in: ctx) == 0)
        #expect(FeedLocalUnread.count(for: other.id, in: ctx) == 2)
    }

    // MARK: - markAsRead

    @Test func markAsReadDecrementsCounterAndClearsReadLater() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 3)
        let article = makeArticle(ctx, feed: feed, isRead: false, isReadLater: true)
        try ctx.save()

        try service.markAsRead(article)

        #expect(article.isRead)
        #expect(article.isReadLater == false)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 2)
        #expect(delegate.badgeUpdateCount == 1)
        #expect(delegate.didMarkArticleAsReadIndividuallyCalls == [article.id])
    }

    @Test func markAsReadIsIdempotent() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 1)
        let article = makeArticle(ctx, feed: feed, isRead: false)
        try ctx.save()

        try service.markAsRead(article)
        try service.markAsRead(article)
        try service.markAsRead(article)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 0)
        #expect(delegate.badgeUpdateCount == 1)
        #expect(delegate.didMarkArticleAsReadIndividuallyCalls.count == 1)
    }

    @Test func markAsReadCounterFloorsAtZero() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        // Counter is already 0 (drift state). Marking an unread
        // article as read must not push the counter to -1.
        let feed = makeFeed(ctx, unreadCount: 0)
        let article = makeArticle(ctx, feed: feed, isRead: false)
        try ctx.save()

        try service.markAsRead(article)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 0)
    }

    // MARK: - markAsUnread

    @Test func markAsUnreadIncrementsCounter() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 0)
        let article = makeArticle(ctx, feed: feed, isRead: true)
        try ctx.save()

        try service.markAsUnread(article)

        #expect(article.isRead == false)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 1)
        #expect(delegate.badgeUpdateCount == 1)
    }

    @Test func markAsUnreadIsIdempotent() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 0)
        let article = makeArticle(ctx, feed: feed, isRead: true)
        try ctx.save()

        try service.markAsUnread(article)
        try service.markAsUnread(article)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 1)
        #expect(delegate.badgeUpdateCount == 1)
    }

    // MARK: - markAsReadBatch

    @Test func batchMarksAllUnreadAndCoalescesDeltas() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feedA = makeFeed(ctx, title: "A", unreadCount: 5)
        let feedB = makeFeed(ctx, title: "B", unreadCount: 3)
        let articles = [
            makeArticle(ctx, feed: feedA, isRead: false),
            makeArticle(ctx, feed: feedA, isRead: false),
            makeArticle(ctx, feed: feedA, isRead: false),
            makeArticle(ctx, feed: feedB, isRead: false),
            makeArticle(ctx, feed: feedB, isRead: false)
        ]
        try ctx.save()

        let changed = try service.markAsReadBatch(articles)

        #expect(changed == 5)
        #expect(FeedLocalUnread.count(for: feedA.id, in: ctx) == 2)
        #expect(FeedLocalUnread.count(for: feedB.id, in: ctx) == 1)
        #expect(delegate.badgeUpdateCount == 1)
        #expect(articles.allSatisfy { $0.isRead })
    }

    @Test func batchSkipsAlreadyReadInputs() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 1)
        let unread = makeArticle(ctx, feed: feed, isRead: false)
        let alreadyRead = makeArticle(ctx, feed: feed, isRead: true)
        try ctx.save()

        let changed = try service.markAsReadBatch([unread, alreadyRead])

        #expect(changed == 1)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 0)
    }

    @Test func emptyBatchIsNoOp() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 5)
        try ctx.save()

        let changed = try service.markAsReadBatch([])

        #expect(changed == 0)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 5)
        #expect(delegate.badgeUpdateCount == 0)
    }

    @Test func batchCounterFloorsAtZero() throws {
        // Drifted counter — batch must not push it negative.
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 1)
        let articles = [
            makeArticle(ctx, feed: feed, isRead: false),
            makeArticle(ctx, feed: feed, isRead: false),
            makeArticle(ctx, feed: feed, isRead: false)
        ]
        try ctx.save()

        _ = try service.markAsReadBatch(articles)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 0)
    }

    @Test func batchDoesNotCallIndividualReadDelegate() throws {
        // markAsReadBatch must NOT fire didMarkArticleAsReadIndividually
        // — that's a current-behaviour preservation contract.
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 2)
        let articles = [
            makeArticle(ctx, feed: feed, isRead: false),
            makeArticle(ctx, feed: feed, isRead: false)
        ]
        try ctx.save()

        _ = try service.markAsReadBatch(articles)

        #expect(delegate.didMarkArticleAsReadIndividuallyCalls.isEmpty)
    }

    // MARK: - markAllAsRead(feed:)

    @Test func markAllAsReadMarksEveryUnreadInFeedAndZeroesCounter() async throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 10)
        let unread = (0..<5).map { _ in makeArticle(ctx, feed: feed, isRead: false) }
        let alreadyRead = makeArticle(ctx, feed: feed, isRead: true)
        try ctx.save()

        try await service.markAllAsRead(feed: feed)

        #expect(unread.allSatisfy { $0.isRead })
        #expect(alreadyRead.isRead)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 0)
        #expect(delegate.badgeUpdateCount == 1)
    }

    // MARK: - deleteArticle

    @Test func deleteArticle_decrementsFeedUnreadCountWhenUnread() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 5)
        let article = makeArticle(ctx, feed: feed, isRead: false)
        try ctx.save()

        try service.deleteArticle(article)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 4)
        #expect(delegate.badgeUpdateCount == 1)

        let remaining = try ctx.fetch(FetchDescriptor<Article>())
        #expect(remaining.isEmpty)
    }

    @Test func deleteArticle_doesNotDecrementWhenAlreadyRead() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 5)
        let article = makeArticle(ctx, feed: feed, isRead: true)
        try ctx.save()

        try service.deleteArticle(article)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 5)
        #expect(delegate.badgeUpdateCount == 1)

        let remaining = try ctx.fetch(FetchDescriptor<Article>())
        #expect(remaining.isEmpty)
    }

    @Test func deleteArticle_handlesOrphanArticle() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        // Orphan: feedID = nil, unread. Counter changes nothing because
        // there's no parent feed to decrement.
        let article = Article(
            guid: UUID().uuidString,
            title: "Orphan",
            publishedAt: Date(),
            url: URL(string: "https://example.com/orphan")!,
            feedID: nil
        )
        article.isRead = false
        ctx.insert(article)
        try ctx.save()

        try service.deleteArticle(article)

        let remaining = try ctx.fetch(FetchDescriptor<Article>())
        #expect(remaining.isEmpty)
    }

    @Test func deleteArticle_danglingFeedID() throws {
        let ctx = try makeModelContext()
        let (service, _) = makeService(ctx)
        // Article points at a feedID that no feed in the store actually
        // has. No crash, just a silent skip of the counter decrement.
        let article = Article(
            guid: UUID().uuidString,
            title: "Dangling",
            publishedAt: Date(),
            url: URL(string: "https://example.com/dangling")!,
            feedID: UUID()
        )
        article.isRead = false
        ctx.insert(article)
        try ctx.save()

        try service.deleteArticle(article)

        let remaining = try ctx.fetch(FetchDescriptor<Article>())
        #expect(remaining.isEmpty)
    }

    // MARK: - deleteArticlesBatch

    @Test func deleteArticlesBatch_coalescesPerFeedDeltas() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feedA = makeFeed(ctx, title: "A", unreadCount: 10)
        let feedB = makeFeed(ctx, title: "B", unreadCount: 5)
        let aUnread = (0..<3).map { _ in makeArticle(ctx, feed: feedA, isRead: false) }
        let bUnread = (0..<2).map { _ in makeArticle(ctx, feed: feedB, isRead: false) }
        let aRead = makeArticle(ctx, feed: feedA, isRead: true)
        try ctx.save()

        let batch = aUnread + bUnread + [aRead]
        let deleted = try service.deleteArticlesBatch(batch)

        #expect(deleted == 6)
        #expect(FeedLocalUnread.count(for: feedA.id, in: ctx) == 7)
        #expect(FeedLocalUnread.count(for: feedB.id, in: ctx) == 3)
        #expect(delegate.badgeUpdateCount == 1)

        let remaining = try ctx.fetch(FetchDescriptor<Article>())
        #expect(remaining.isEmpty)
    }

    // MARK: - opt-out save (transaction atomicity)

    /// PR #18 round 2: callers that combine `deleteArticle` with
    /// additional mutations (e.g. delete-feed-with-articles flows)
    /// need to coalesce everything into one save so a mid-flight
    /// failure can't leave the article gone but the feed lingering.
    /// `save: false` stages the delete + counter decrement but
    /// leaves the persist + badge refresh to the caller.
    @Test func deleteArticle_withSaveFalse_doesNotPersistUntilCallerSaves() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 5)
        let article = makeArticle(ctx, feed: feed, isRead: false)
        try ctx.save()

        try service.deleteArticle(article, save: false)

        // Counter decrement happens in-memory immediately so any
        // observer querying the parent feed sees the corrected value.
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 4)
        // The delete is staged in the context but not persisted —
        // the caller's save boundary owns the commit.
        #expect(ctx.hasChanges)
        #expect(delegate.badgeUpdateCount == 0)

        // Caller commits — now the persist + behaviour matches the
        // default `save: true` path.
        try ctx.save()
        #expect(ctx.hasChanges == false)
        let remaining = try ctx.fetch(FetchDescriptor<Article>())
        #expect(remaining.isEmpty)
    }

    /// Same opt-out semantics for the batch path — counters update
    /// in-memory, deletes are staged, single caller-owned save commits
    /// everything together with whatever other mutations the caller
    /// stacks on top (feed delete, ReadingProgress wipe, etc.).
    @Test func deleteArticlesBatch_withSaveFalse_coalescesIntoSingleCallerSave() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feedA = makeFeed(ctx, title: "A", unreadCount: 10)
        let feedB = makeFeed(ctx, title: "B", unreadCount: 5)
        let aUnread = (0..<3).map { _ in makeArticle(ctx, feed: feedA, isRead: false) }
        let bUnread = (0..<2).map { _ in makeArticle(ctx, feed: feedB, isRead: false) }
        let aRead = makeArticle(ctx, feed: feedA, isRead: true)
        try ctx.save()

        let batch = aUnread + bUnread + [aRead]
        let deleted = try service.deleteArticlesBatch(batch, save: false)

        #expect(deleted == 6)
        #expect(FeedLocalUnread.count(for: feedA.id, in: ctx) == 7)
        #expect(FeedLocalUnread.count(for: feedB.id, in: ctx) == 3)
        #expect(ctx.hasChanges)
        #expect(delegate.badgeUpdateCount == 0)

        // Caller now does their own single save (could be combined
        // with feed deletes etc. in a real call site).
        try ctx.save()
        #expect(ctx.hasChanges == false)
        let remaining = try ctx.fetch(FetchDescriptor<Article>())
        #expect(remaining.isEmpty)
    }

    @Test func deleteArticlesBatch_emptyArrayIsNoOp() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feed = makeFeed(ctx, unreadCount: 5)
        try ctx.save()

        let deleted = try service.deleteArticlesBatch([])

        #expect(deleted == 0)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 5)
        #expect(delegate.badgeUpdateCount == 0)
    }

    // MARK: - markAllAsReadGlobal

    @Test func markAllAsReadGlobalZeroesEveryFeed() throws {
        let ctx = try makeModelContext()
        let (service, delegate) = makeService(ctx)
        let feedA = makeFeed(ctx, title: "A", unreadCount: 5)
        let feedB = makeFeed(ctx, title: "B", unreadCount: 3)
        let feedC = makeFeed(ctx, title: "C", unreadCount: 0)
        for _ in 0..<5 { makeArticle(ctx, feed: feedA, isRead: false) }
        for _ in 0..<3 { makeArticle(ctx, feed: feedB, isRead: false) }
        try ctx.save()

        try service.markAllAsReadGlobal()

        #expect(FeedLocalUnread.count(for: feedA.id, in: ctx) == 0)
        #expect(FeedLocalUnread.count(for: feedB.id, in: ctx) == 0)
        #expect(FeedLocalUnread.count(for: feedC.id, in: ctx) == 0)
        #expect(delegate.badgeUpdateCount == 1)

        // Spot-check: every article in the store is now isRead = true.
        let allArticles = try ctx.fetch(FetchDescriptor<Article>())
        #expect(allArticles.allSatisfy { $0.isRead })
    }
}
