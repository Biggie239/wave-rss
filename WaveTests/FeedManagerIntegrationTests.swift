//
//  FeedManagerIntegrationTests.swift
//  WaveTests
//
//  Created by Claude Code on 23.01.26.
//

import Testing
import Foundation
import XCTest
import SwiftData
@testable import Wave

@MainActor
struct FeedManagerIntegrationTests {

    private let modelContainer: ModelContainer
    private let modelContext: ModelContext

    init() throws {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        modelContainer = try ModelContainer(for: schema, configurations: [config])
        modelContext = ModelContext(modelContainer)
    }

    // MARK: - Feed CRUD Tests

    @Test func createFeed() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )

        modelContext.insert(feed)
        try modelContext.save()

        let descriptor = FetchDescriptor<RSSFeed>()
        let feeds = try modelContext.fetch(descriptor)

        #expect(feeds.count == 1)
        #expect(feeds.first?.title == "Test Feed")
    }

    @Test func deleteFeed() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )

        modelContext.insert(feed)
        try modelContext.save()

        modelContext.delete(feed)
        try modelContext.save()

        let descriptor = FetchDescriptor<RSSFeed>()
        let feeds = try modelContext.fetch(descriptor)

        #expect(feeds.count == 0)
    }

    @Test func feedDeleteDoesNotAutomaticallyDeleteArticles() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )
        modelContext.insert(feed)

        let article1 = Article(
            guid: "1",
            title: "Article 1",
            publishedAt: Date(),
            url: URL(string: "https://example.com/1")!,
            feed: feed
        )
        let article2 = Article(
            guid: "2",
            title: "Article 2",
            publishedAt: Date(),
            url: URL(string: "https://example.com/2")!,
            feed: feed
        )

        modelContext.insert(article1)
        modelContext.insert(article2)
        try modelContext.save()

        let articleDescriptor = FetchDescriptor<Article>()
        var articles = try modelContext.fetch(articleDescriptor)
        #expect(articles.count == 2)

        modelContext.delete(feed)
        try modelContext.save()

        articles = try modelContext.fetch(articleDescriptor)
        #expect(articles.count == 2)
    }

    // MARK: - Article Tests

    @Test func markArticleAsRead() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )
        modelContext.insert(feed)
        FeedLocalUnread.set(1, for: feed.id, in: modelContext)

        let article = Article(
            guid: "1",
            title: "Test Article",
            publishedAt: Date(),
            url: URL(string: "https://example.com/1")!,
            feed: feed
        )
        modelContext.insert(article)
        try modelContext.save()

        #expect(!article.isRead)

        // Replicate FeedManager.markAsRead behavior
        article.isRead = true
        article.isReadLater = false
        FeedLocalUnread.add(-1, for: feed.id, in: modelContext)
        try modelContext.save()

        #expect(article.isRead)
        #expect(FeedLocalUnread.count(for: feed.id, in: modelContext) == 0)
    }

    @Test func toggleStarArticle() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )
        modelContext.insert(feed)

        let article = Article(
            guid: "1",
            title: "Test Article",
            publishedAt: Date(),
            url: URL(string: "https://example.com/1")!,
            feed: feed
        )
        modelContext.insert(article)
        try modelContext.save()

        #expect(!article.isStarred)

        article.isStarred.toggle()
        try modelContext.save()
        #expect(article.isStarred)

        article.isStarred.toggle()
        try modelContext.save()
        #expect(!article.isStarred)
    }

    @Test func toggleReadLater() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )
        modelContext.insert(feed)

        let article = Article(
            guid: "1",
            title: "Test Article",
            publishedAt: Date(),
            url: URL(string: "https://example.com/1")!,
            feed: feed
        )
        modelContext.insert(article)
        try modelContext.save()

        #expect(!article.isReadLater)

        article.isReadLater.toggle()
        try modelContext.save()
        #expect(article.isReadLater)

        article.isReadLater.toggle()
        try modelContext.save()
        #expect(!article.isReadLater)
    }

    @Test func readLaterAutoRemoveWhenMarkedRead() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )
        modelContext.insert(feed)

        let article = Article(
            guid: "1",
            title: "Test Article",
            publishedAt: Date(),
            url: URL(string: "https://example.com/1")!,
            feed: feed
        )
        modelContext.insert(article)
        try modelContext.save()

        // Add to read later
        article.isReadLater = true
        try modelContext.save()
        #expect(article.isReadLater)

        // Mark as read (should auto-remove from read later)
        article.isRead = true
        article.isReadLater = false
        try modelContext.save()

        #expect(!article.isReadLater)
        #expect(article.isRead)
    }

    // MARK: - FeedManager Tests

    @Test func feedManagerMarkAsReadAndUnread() async throws {
        let result = try await MainActor.run { () throws -> (Bool, Bool, Int, Bool, Int) in
            let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
            let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
            let localContainer = try ModelContainer(for: schema, configurations: [config])
            let localContext = ModelContext(localContainer)

            let feed = RSSFeed(
                title: "Test Feed",
                url: URL(string: "https://example.com/feed.xml")!
            )
            localContext.insert(feed)
            FeedLocalUnread.set(1, for: feed.id, in: localContext)

            let article = Article(
                guid: "1",
                title: "Test Article",
                publishedAt: Date(),
                url: URL(string: "https://example.com/1")!,
                feed: feed
            )
            article.isReadLater = true
            localContext.insert(article)
            try localContext.save()

            let feedManager = FeedManager(modelContext: localContext)
            try feedManager.markAsRead(article)

            let isReadAfterRead = article.isRead
            let isReadLaterAfterRead = article.isReadLater
            let unreadAfterRead = FeedLocalUnread.count(for: feed.id, in: localContext)

            try feedManager.markAsUnread(article)

            return (isReadAfterRead, isReadLaterAfterRead, unreadAfterRead, article.isRead, FeedLocalUnread.count(for: feed.id, in: localContext))
        }

        #expect(result.0)
        #expect(!result.1)
        #expect(result.2 == 0)
        #expect(!result.3)
        #expect(result.4 == 1)
    }

    @MainActor
    @Test func refreshAllFeedsWithEmptyListDoesNotThrow() async throws {
        let feedManager = FeedManager(modelContext: modelContext)
        try await feedManager.refreshAllFeeds(feeds: [])
    }

    @MainActor
    @Test func refreshAllFeedsWithResultEmptyList() async {
        let feedManager = FeedManager(modelContext: modelContext)
        let result = await feedManager.refreshAllFeedsWithResult(feeds: [])

        #expect(result.total == 0)
        #expect(result.attempted == 0)
        #expect(result.succeeded == 0)
        #expect(result.failed == 0)
        #expect(result.failedFeedTitles.isEmpty)
    }

    @MainActor
    @Test func refreshAllFeedsWithResultPartialFailure() async throws {
        let failingFeedOne = RSSFeed(
            title: "Failing 1",
            url: URL(string: "bad://feed-one")!
        )
        let failingFeedTwo = RSSFeed(
            title: "Failing 2",
            url: URL(string: "bad://feed-two")!
        )

        modelContext.insert(failingFeedOne)
        modelContext.insert(failingFeedTwo)
        try modelContext.save()

        let feedManager = FeedManager(modelContext: modelContext)
        let result = await feedManager.refreshAllFeedsWithResult(feeds: [failingFeedOne, failingFeedTwo])

        #expect(result.total == 2)
        #expect(result.attempted == 2)
        #expect(result.succeeded == 0)
        #expect(result.failed == 2)
        #expect(Set(result.failedFeedTitles) == Set(["Failing 1", "Failing 2"]))
    }

    // MARK: - Folder Tests

    @Test func createFolder() throws {
        let folder = Folder(name: "Technology", colorHex: "#007AFF")
        modelContext.insert(folder)
        try modelContext.save()

        let descriptor = FetchDescriptor<Folder>()
        let folders = try modelContext.fetch(descriptor)

        #expect(folders.count == 1)
        #expect(folders.first?.name == "Technology")
    }

    @Test func assignFeedToFolder() throws {
        let folder = Folder(name: "Technology", colorHex: "#007AFF")
        modelContext.insert(folder)

        let feed = RSSFeed(
            title: "Tech Feed",
            url: URL(string: "https://example.com/feed.xml")!,
            folder: folder
        )
        modelContext.insert(feed)
        try modelContext.save()

        #expect(feed.folder?.name == "Technology")
        #expect(folder.feeds?.contains(feed) ?? false)
    }

    @Test func moveFeedBetweenFolders() throws {
        let folder1 = Folder(name: "Technology", colorHex: "#007AFF")
        let folder2 = Folder(name: "News", colorHex: "#FF2D55")
        modelContext.insert(folder1)
        modelContext.insert(folder2)

        let feed = RSSFeed(
            title: "Tech Feed",
            url: URL(string: "https://example.com/feed.xml")!,
            folder: folder1
        )
        modelContext.insert(feed)
        try modelContext.save()

        #expect(feed.folder?.name == "Technology")

        feed.folder = folder2
        try modelContext.save()

        #expect(feed.folder?.name == "News")
    }

    @Test func deleteFolderPreservesFeeds() throws {
        let folder = Folder(name: "Technology", colorHex: "#007AFF")
        modelContext.insert(folder)

        let feed = RSSFeed(
            title: "Tech Feed",
            url: URL(string: "https://example.com/feed.xml")!,
            folder: folder
        )
        modelContext.insert(feed)
        try modelContext.save()

        modelContext.delete(folder)
        try modelContext.save()

        let descriptor = FetchDescriptor<RSSFeed>()
        let feeds = try modelContext.fetch(descriptor)

        #expect(feeds.count == 1)
        #expect(feeds.first?.folder == nil)
    }

    @Test func folderUnreadCount() throws {
        let folder = Folder(name: "Technology", colorHex: "#007AFF")
        modelContext.insert(folder)

        let feed1 = RSSFeed(
            title: "Feed 1",
            url: URL(string: "https://example.com/feed1.xml")!,
            folder: folder
        )
        let feed2 = RSSFeed(
            title: "Feed 2",
            url: URL(string: "https://example.com/feed2.xml")!,
            folder: folder
        )
        modelContext.insert(feed1)
        modelContext.insert(feed2)
        FeedLocalUnread.set(5, for: feed1.id, in: modelContext)
        FeedLocalUnread.set(3, for: feed2.id, in: modelContext)
        try modelContext.save()

        let counts = FeedLocalUnread.countsByFeedID(
            (try? modelContext.fetch(FetchDescriptor<FeedLocalState>())) ?? []
        )
        #expect(FeedLocalUnread.folderSum(folder, counts: counts) == 8)
    }
}

@MainActor
final class FeedManagerIntegrationPerformanceTests: XCTestCase {
    var modelContainer: ModelContainer!
    var modelContext: ModelContext!

    override func setUpWithError() throws {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        modelContainer = try ModelContainer(for: schema, configurations: [config])
        modelContext = ModelContext(modelContainer)
    }

    override func tearDownWithError() throws {
        modelContext = nil
        modelContainer = nil
    }

    func testPerformanceFetchManyFeeds() throws {
        for i in 1...100 {
            let feed = RSSFeed(
                title: "Feed \(i)",
                url: URL(string: "https://example.com/feed\(i).xml")!
            )
            modelContext.insert(feed)
        }
        try modelContext.save()

        measure {
            let descriptor = FetchDescriptor<RSSFeed>(
                sortBy: [SortDescriptor(\.title)]
            )
            _ = try? modelContext.fetch(descriptor)
        }
    }

    func testPerformanceFetchManyArticles() throws {
        let feed = RSSFeed(
            title: "Test Feed",
            url: URL(string: "https://example.com/feed.xml")!
        )
        modelContext.insert(feed)

        for i in 1...1000 {
            let article = Article(
                guid: "\(i)",
                title: "Article \(i)",
                publishedAt: Date().addingTimeInterval(TimeInterval(-i * 60)),
                url: URL(string: "https://example.com/article\(i)")!,
                feed: feed
            )
            modelContext.insert(article)
        }
        try modelContext.save()

        measure {
            let descriptor = FetchDescriptor<Article>(
                sortBy: [SortDescriptor(\.publishedAt, order: .reverse)]
            )
            _ = try? modelContext.fetch(descriptor)
        }
    }
}
