import Testing
import Foundation
import SwiftData
@testable import Wave

/// Pins the semantics of the denormalised home-unread aggregation that
/// replaces `HomeView.fetchTotalUnreadCount()`'s full-fetch scan.
///
/// The legacy implementation fetched **every** unread `Article`, then
/// filtered by `feed.showInHome` in memory. The new path sums
/// local `FeedLocalState.unreadCount` over visible feeds and adds a tight
/// `fetchCount` for orphan unread articles (`feedID == nil`).
///
/// These tests lock the pure aggregation helper in place so future
/// refactors can't accidentally regress the four article-state cases:
/// visible feed unread, hidden feed unread, orphan unread, dangling
/// feedID unread. The SwiftData orphan `fetchCount` itself is covered
/// elsewhere (`UnreadCountServiceTests`); here we focus on the pure
/// sum so the unit test stays fast and deterministic.
@MainActor
struct HomeUnreadCountAggregationTests {


    // MARK: - Fixtures

    private func makeContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @discardableResult
    private func makeFeed(
        _ ctx: ModelContext,
        title: String,
        showInHome: Bool
    ) -> RSSFeed {
        let feed = RSSFeed(title: title, url: URL(string: "https://example.com/\(title)")!)
        feed.showInHome = showInHome
        ctx.insert(feed)
        return feed
    }

    // MARK: - Pure aggregation

    @Test func _homeFeedSum_sumsOnlyShowInHomeFeeds() throws {
        let ctx = try makeContext()
        let a = makeFeed(ctx, title: "A", showInHome: true)
        let b = makeFeed(ctx, title: "B", showInHome: false)
        let c = makeFeed(ctx, title: "C", showInHome: true)
        try ctx.save()

        let sum = HomeUnreadCountAggregator.homeFeedSum(
            feeds: [a, b, c],
            unreadCounts: [a.id: 5, b.id: 3, c.id: 7]
        )

        #expect(sum == 12)
    }

    @Test func _homeFeedSum_emptyFeeds_returnsZero() {
        #expect(HomeUnreadCountAggregator.homeFeedSum(feeds: [], unreadCounts: [:]) == 0)
    }

    @Test func _homeFeedSum_allHidden_returnsZero() throws {
        let ctx = try makeContext()
        let a = makeFeed(ctx, title: "A", showInHome: false)
        let b = makeFeed(ctx, title: "B", showInHome: false)
        try ctx.save()

        #expect(HomeUnreadCountAggregator.homeFeedSum(
            feeds: [a, b],
            unreadCounts: [a.id: 4, b.id: 9]
        ) == 0)
    }

    @Test func _homeFeedSum_allVisibleZeroCounts_returnsZero() throws {
        let ctx = try makeContext()
        let a = makeFeed(ctx, title: "A", showInHome: true)
        let b = makeFeed(ctx, title: "B", showInHome: true)
        try ctx.save()

        #expect(HomeUnreadCountAggregator.homeFeedSum(
            feeds: [a, b],
            unreadCounts: [a.id: 0, b.id: 0]
        ) == 0)
    }

    @Test func _homeFeedSum_singleVisibleFeed_returnsItsCount() throws {
        let ctx = try makeContext()
        let a = makeFeed(ctx, title: "Only", showInHome: true)
        try ctx.save()

        #expect(HomeUnreadCountAggregator.homeFeedSum(
            feeds: [a],
            unreadCounts: [a.id: 42]
        ) == 42)
    }
}
