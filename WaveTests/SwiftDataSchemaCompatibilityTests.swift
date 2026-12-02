import Testing
import Foundation
import SwiftData
@testable import Wave

struct SwiftDataSchemaCompatibilityTests {
    @MainActor
    @Test func modelContainerAllowsDuplicateIDsWhenUniqueConstraintsRemoved() throws {
        let schema = Schema([User.self, RSSFeed.self, FeedLocalState.self, Article.self, Folder.self])
        let configuration = ModelConfiguration(
            "Tests",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)

        let sharedID = UUID()
        let firstFolder = Folder(name: "One")
        firstFolder.id = sharedID
        let secondFolder = Folder(name: "Two")
        secondFolder.id = sharedID

        context.insert(firstFolder)
        context.insert(secondFolder)

        try context.save()
    }

    @MainActor
    @Test func articleUsesFeedIDReference() throws {
        let schema = Schema([User.self, RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, ReadingProgress.self])
        let configuration = ModelConfiguration(
            "Tests-ArticleFeedID",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        let context = ModelContext(container)

        let feed = RSSFeed(title: "Feed", url: URL(string: "https://example.com/feed.xml")!)
        context.insert(feed)

        let article = Article(
            guid: "guid-1",
            title: "Article",
            publishedAt: Date(),
            url: URL(string: "https://example.com/article")!,
            feed: feed
        )
        context.insert(article)
        try context.save()

        #expect(article.feedID == feed.id)
    }

    @MainActor
    @Test func modelContainerFactoryCreatesSplitStoreContainer() throws {
        let container = try ModelContainerFactory.makeModelContainer(isRunningTests: true)
        let context = ModelContext(container)

        let folder = Folder(name: "Tech")
        let feed = RSSFeed(title: "Feed", url: URL(string: "https://example.com/feed.xml")!, folder: folder)
        let user = User(email: "user@example.com", displayName: "User")
        let article = Article(
            guid: "guid-1",
            title: "Article",
            publishedAt: Date(),
            url: URL(string: "https://example.com/article")!,
            feedID: feed.id
        )

        context.insert(folder)
        context.insert(feed)
        context.insert(user)
        context.insert(article)

        try context.save()
    }
}
