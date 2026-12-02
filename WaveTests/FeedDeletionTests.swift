import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct FeedDeletionTests {

    private let container: ModelContainer

    init() throws {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
    }

    @Test func deleteRemovesFeedAndItsArticles() throws {
        let context = ModelContext(container)
        let feed = RSSFeed(title: "To Delete", url: URL(string: "https://example.com/gone")!)
        context.insert(feed)
        FeedLocalUnread.set(2, for: feed.id, in: context)

        let keepFeed = RSSFeed(title: "Keep", url: URL(string: "https://example.com/keep")!)
        context.insert(keepFeed)
        FeedLocalUnread.set(1, for: keepFeed.id, in: context)

        context.insert(Article(
            guid: "gone-1",
            title: "Gone A",
            publishedAt: Date(),
            url: URL(string: "https://example.com/a")!,
            summary: nil,
            feedID: feed.id
        ))
        context.insert(Article(
            guid: "gone-2",
            title: "Gone B",
            publishedAt: Date(),
            url: URL(string: "https://example.com/b")!,
            summary: nil,
            feedID: feed.id
        ))
        let keepArticle = Article(
            guid: "keep-1",
            title: "Keep me",
            publishedAt: Date(),
            url: URL(string: "https://example.com/c")!,
            summary: nil,
            feedID: keepFeed.id
        )
        keepArticle.isRead = false
        context.insert(keepArticle)
        try context.save()

        let deletedFeedID = feed.id
        FeedDeletion.delete(feed, in: context, center: nil)

        let remainingFeeds = try context.fetch(FetchDescriptor<RSSFeed>())
        #expect(remainingFeeds.map(\.id) == [keepFeed.id])
        #expect(try context.fetch(FetchDescriptor<FeedLocalState>()).map(\.feedID) == [keepFeed.id])
        #expect(FeedLocalUnread.count(for: deletedFeedID, in: context) == 0)
        #expect(FeedLocalUnread.count(for: keepFeed.id, in: context) == 1)

        let remainingArticles = try context.fetch(FetchDescriptor<Article>())
        #expect(remainingArticles.map(\.guid) == ["keep-1"])
        #expect(remainingArticles.first?.feedID == keepFeed.id)
    }
}
