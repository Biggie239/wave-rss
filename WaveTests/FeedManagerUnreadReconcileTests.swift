import Testing
import Foundation
import SwiftData
@testable import Wave

/// Tests for `FeedManager.reconcileUnreadCount(for:)` — the self-healing
/// drift-fix between the denormalised local unread counter and
/// the actual unread Article records.
@MainActor
struct FeedManagerUnreadReconcileTests {

    private let modelContainer: ModelContainer
    private let modelContext: ModelContext
    private let feedManager: FeedManager

    init() throws {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        modelContainer = try ModelContainer(for: schema, configurations: [config])
        modelContext = ModelContext(modelContainer)
        feedManager = FeedManager(modelContext: modelContext)
    }

    // MARK: - Helpers

    private func makeFeed(unreadCount: Int = 0) throws -> RSSFeed {
        let feed = RSSFeed(
            title: "Test",
            url: URL(string: "https://example.com/feed.xml")!
        )
        modelContext.insert(feed)
        FeedLocalUnread.set(unreadCount, for: feed.id, in: modelContext)
        try modelContext.save()
        return feed
    }

    @discardableResult
    private func makeArticle(feedID: UUID, isRead: Bool) throws -> Article {
        let article = Article(
            guid: UUID().uuidString,
            title: "T",
            publishedAt: Date(),
            url: URL(string: "https://example.com/\(UUID().uuidString)")!,
            feedID: feedID
        )
        article.isRead = isRead
        modelContext.insert(article)
        try modelContext.save()
        return article
    }

    // MARK: - Tests

    @Test func reconcileReturnsFalseWhenAlreadyConsistent() throws {
        let feed = try makeFeed(unreadCount: 2)
        try makeArticle(feedID: feed.id, isRead: false)
        try makeArticle(feedID: feed.id, isRead: false)

        let reconciled = feedManager.reconcileUnreadCount(for: feed)

        #expect(!reconciled)
        #expect(FeedLocalUnread.count(for: feed.id, in: modelContext) == 2)
    }

    @Test func reconcileFixesOverCounter() throws {
        // Counter says 5 unread; in reality there are zero articles.
        // This is the SmartDroid scenario — the badge stays stuck even
        // though the article list is empty.
        let feed = try makeFeed(unreadCount: 5)

        let reconciled = feedManager.reconcileUnreadCount(for: feed)

        #expect(reconciled)
        #expect(FeedLocalUnread.count(for: feed.id, in: modelContext) == 0)
    }

    @Test func reconcileFixesUnderCounter() throws {
        // Counter says 0; in reality there are 3 unread articles. The
        // counter would never recover without reconciliation because
        // refresh only ADDS to it.
        let feed = try makeFeed(unreadCount: 0)
        try makeArticle(feedID: feed.id, isRead: false)
        try makeArticle(feedID: feed.id, isRead: false)
        try makeArticle(feedID: feed.id, isRead: false)

        let reconciled = feedManager.reconcileUnreadCount(for: feed)

        #expect(reconciled)
        #expect(FeedLocalUnread.count(for: feed.id, in: modelContext) == 3)
    }

    @Test func reconcileIgnoresArticlesFromOtherFeeds() throws {
        let feedA = try makeFeed(unreadCount: 0)
        let feedB = try makeFeed(unreadCount: 0)
        try makeArticle(feedID: feedA.id, isRead: false)
        try makeArticle(feedID: feedB.id, isRead: false)
        try makeArticle(feedID: feedB.id, isRead: false)

        feedManager.reconcileUnreadCount(for: feedA)
        feedManager.reconcileUnreadCount(for: feedB)

        #expect(FeedLocalUnread.count(for: feedA.id, in: modelContext) == 1)
        #expect(FeedLocalUnread.count(for: feedB.id, in: modelContext) == 2)
    }

    @Test func reconcileIgnoresReadArticles() throws {
        let feed = try makeFeed(unreadCount: 5)
        try makeArticle(feedID: feed.id, isRead: true)
        try makeArticle(feedID: feed.id, isRead: true)
        try makeArticle(feedID: feed.id, isRead: false)

        let reconciled = feedManager.reconcileUnreadCount(for: feed)

        #expect(reconciled)
        #expect(FeedLocalUnread.count(for: feed.id, in: modelContext) == 1)
    }

    // MARK: - HTTPS upgrade

    @Test func upgradedToHTTPSReturnsHTTPSForHTTPURL() {
        let url = URL(string: "http://9to5google.com/feed/")!
        let upgraded = FeedManager.upgradedToHTTPS(url)
        #expect(upgraded?.absoluteString == "https://9to5google.com/feed/")
    }

    @Test func upgradedToHTTPSReturnsNilForAlreadySecureURL() {
        let url = URL(string: "https://example.com/feed.xml")!
        #expect(FeedManager.upgradedToHTTPS(url) == nil)
    }

    @Test func upgradedToHTTPSReturnsNilForNonHTTPScheme() {
        let url = URL(string: "feed://example.com/rss")!
        #expect(FeedManager.upgradedToHTTPS(url) == nil)
    }

    @Test func upgradedToHTTPSPreservesPathQueryAndFragment() {
        let url = URL(string: "http://example.com/feed.xml?foo=bar#section")!
        let upgraded = FeedManager.upgradedToHTTPS(url)
        #expect(upgraded?.absoluteString == "https://example.com/feed.xml?foo=bar#section")
    }

    @Test func migrateLegacyHTTPFeedsRewritesAllHTTPURLs() throws {
        let feed1 = try makeFeed()
        feed1.url = URL(string: "http://9to5google.com/feed/")!
        let feed2 = try makeFeed()
        feed2.url = URL(string: "https://example.com/already-secure")!
        let feed3 = try makeFeed()
        feed3.url = URL(string: "http://smartdroid.de/feed/")!
        try modelContext.save()

        let migrated = feedManager.migrateLegacyHTTPFeedsToHTTPS()

        #expect(migrated == 2)
        #expect(feed1.url.scheme == "https")
        #expect(feed2.url.scheme == "https")  // unchanged
        #expect(feed3.url.scheme == "https")
    }

    @Test func migrateLegacyHTTPFeedsIsIdempotent() throws {
        let feed = try makeFeed()
        feed.url = URL(string: "http://example.com/feed")!
        try modelContext.save()

        #expect(feedManager.migrateLegacyHTTPFeedsToHTTPS() == 1)
        #expect(feedManager.migrateLegacyHTTPFeedsToHTTPS() == 0)
    }
}
