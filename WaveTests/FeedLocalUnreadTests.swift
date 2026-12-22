import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct FeedLocalUnreadTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = TestStores.configuration()
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @Test func setAndCountStayOnLocalState() throws {
        let ctx = try makeContext()
        let feed = RSSFeed(title: "Local", url: URL(string: "https://example.com/local")!)
        ctx.insert(feed)
        FeedLocalUnread.set(4, for: feed.id, in: ctx)
        try ctx.save()

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 4)
        FeedLocalUnread.add(-1, for: feed.id, in: ctx)
        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 3)
        #expect(FeedLocalUnread.total(in: ctx) == 3)
    }

    @Test func backfillCountsUnreadArticlesNotAMissingCloudField() throws {
        let ctx = try makeContext()
        let feed = RSSFeed(title: "Backfill", url: URL(string: "https://example.com/bf")!)
        ctx.insert(feed)
        let unread = Article(
            guid: "u1",
            title: "Unread",
            publishedAt: Date(),
            url: URL(string: "https://example.com/u1")!,
            feedID: feed.id
        )
        unread.isRead = false
        let read = Article(
            guid: "r1",
            title: "Read",
            publishedAt: Date(),
            url: URL(string: "https://example.com/r1")!,
            feedID: feed.id
        )
        read.isRead = true
        ctx.insert(unread)
        ctx.insert(read)
        try ctx.save()

        try FeedLocalUnread.backfillMissing(in: ctx)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 1)
    }

    @Test func backfillDoesNotOverwriteAnExistingLocalCount() throws {
        let ctx = try makeContext()
        let feed = RSSFeed(title: "Existing", url: URL(string: "https://example.com/ex")!)
        ctx.insert(feed)
        FeedLocalUnread.set(99, for: feed.id, in: ctx)
        ctx.insert(Article(
            guid: "u1",
            title: "Unread",
            publishedAt: Date(),
            url: URL(string: "https://example.com/u1")!,
            feedID: feed.id
        ))
        try ctx.save()

        try FeedLocalUnread.backfillMissing(in: ctx)

        #expect(FeedLocalUnread.count(for: feed.id, in: ctx) == 99)
    }

    @Test func folderSumUsesLocalCountsNotCloudFeeds() throws {
        let ctx = try makeContext()
        let folder = Folder(name: "News")
        ctx.insert(folder)
        let feedA = RSSFeed(title: "A", url: URL(string: "https://example.com/a")!, folder: folder)
        let feedB = RSSFeed(title: "B", url: URL(string: "https://example.com/b")!, folder: folder)
        ctx.insert(feedA)
        ctx.insert(feedB)
        FeedLocalUnread.set(2, for: feedA.id, in: ctx)
        FeedLocalUnread.set(5, for: feedB.id, in: ctx)
        try ctx.save()

        let counts = FeedLocalUnread.countsByFeedID(
            try ctx.fetch(FetchDescriptor<FeedLocalState>())
        )
        #expect(FeedLocalUnread.folderSum(folder, counts: counts) == 7)
    }

    @Test func feedLocalStateLivesOnlyOnTheLocalSchema() {
        let cloudNames = Schema([RSSFeed.self, Folder.self, SyncedProfile.self]).entities.map(\.name)
        let localNames = Schema([
            Article.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            FeedLocalState.self
        ]).entities.map(\.name)

        #expect(!cloudNames.contains("FeedLocalState"))
        #expect(localNames.contains("FeedLocalState"))
    }

    @Test func uniqueLocalStateDoesNotBlockSplitCloudContainer() throws {
        let schema = Schema([
            RSSFeed.self, Folder.self, SyncedProfile.self, Article.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self, FeedLocalState.self
        ])
        let cloudSchema = Schema([RSSFeed.self, Folder.self, SyncedProfile.self])
        let localSchema = Schema([
            Article.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            FeedLocalState.self
        ])
        // Stays in memory on purpose: the test is about CloudKit validation,
        // and a file store with CloudKit would talk to iCloud. It is the only
        // in-memory store of this container and runs on the main thread (B-105).
        let cloud = ModelConfiguration(
            "CloudUnique-\(UUID().uuidString)",
            schema: cloudSchema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .automatic
        )
        let local = TestStores.configuration(
            "LocalUnique-\(UUID().uuidString)",
            schema: localSchema
        )
        _ = try ModelContainer(for: schema, configurations: [cloud, local])
    }

    @Test func setReusesASingleLocalRow() throws {
        let ctx = try makeContext()
        let feedID = UUID()
        FeedLocalUnread.set(1, for: feedID, in: ctx)
        FeedLocalUnread.set(4, for: feedID, in: ctx)
        try ctx.save()

        let rows = try ctx.fetch(
            FetchDescriptor<FeedLocalState>(
                predicate: #Predicate<FeedLocalState> { $0.feedID == feedID }
            )
        )
        #expect(rows.count == 1)
        #expect(rows.first?.unreadCount == 4)
    }

    @Test func recordCollapsesUnsavedDuplicateFeedIDs() throws {
        let ctx = try makeContext()
        let feedID = UUID()
        ctx.insert(FeedLocalState(feedID: feedID, unreadCount: 1))
        ctx.insert(FeedLocalState(feedID: feedID, unreadCount: 4))

        #expect(FeedLocalUnread.record(for: feedID, in: ctx).unreadCount == 4)
        try ctx.save()

        let rows = try ctx.fetch(
            FetchDescriptor<FeedLocalState>(
                predicate: #Predicate<FeedLocalState> { $0.feedID == feedID }
            )
        )
        #expect(rows.count == 1)
        #expect(rows.first?.unreadCount == 4)
    }
}
