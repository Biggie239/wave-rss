import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct DuplicateArticleBackfillTests {

    private func makeContext() throws -> ModelContext {
        let schema = Schema([User.self, RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, ReadingProgress.self])
        let configuration = ModelConfiguration(
            "Tests-Backfill-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return ModelContext(container)
    }

    @Test func collapsesCrossFeedDuplicatesByGuid() throws {
        let context = try makeContext()
        let tagesschau = RSSFeed(title: "Tagesschau", url: URL(string: "https://example.com/ts.xml")!)
        let sportschau = RSSFeed(title: "Sportschau", url: URL(string: "https://example.com/ss.xml")!)
        context.insert(tagesschau)
        context.insert(sportschau)

        let sharedURL = URL(string: "https://example.com/article/123")!
        let now = Date()

        let firstCopy = Article(
            guid: "shared-guid",
            title: "Same Story",
            publishedAt: now,
            url: sharedURL,
            feedID: tagesschau.id
        )
        firstCopy.isRead = true
        let secondCopy = Article(
            guid: "shared-guid",
            title: "Same Story",
            publishedAt: now,
            url: sharedURL,
            feedID: sportschau.id
        )
        secondCopy.isStarred = true
        context.insert(firstCopy)
        context.insert(secondCopy)
        FeedLocalUnread.set(1, for: sportschau.id, in: context) // pretend Sportschau hadn't been read
        try context.save()

        let outcome = DuplicateArticleBackfillManager.run(modelContext: context)

        #expect(outcome.groupsExamined == 1)
        #expect(outcome.duplicatesRemoved == 1)

        let survivors = try context.fetch(FetchDescriptor<Article>())
        #expect(survivors.count == 1)
        let survivor = try #require(survivors.first)
        // Merged: starred from one copy, read from the other.
        #expect(survivor.isStarred)
        #expect(survivor.isRead)
        // The survivor lives on Sportschau (it was the starred copy),
        // and its merged `isRead = true` means Sportschau's counter
        // must drop from 1 to 0. Without the survivor-flip reconcile
        // the counter would stay at 1 (Codex P1, PR #7).
        #expect(survivor.feedID == sportschau.id)
        #expect(FeedLocalUnread.count(for: sportschau.id, in: context) == 0)
    }

    /// Direct regression for the survivor-flip path: survivor is interacted
    /// (starred) and unread, the duplicate is read. Merge flips the survivor
    /// to read; the survivor's feed counter must reconcile or the badge
    /// stays high until the next full reconcile pass.
    @Test func survivorFlippedToReadDecrementsItsFeedCounter() throws {
        let context = try makeContext()
        let feed = RSSFeed(title: "Mixed", url: URL(string: "https://example.com/m.xml")!)
        context.insert(feed)

        let sharedURL = URL(string: "https://example.com/article/777")!
        let now = Date()

        let starredUnread = Article(
            guid: "shared-777",
            title: "Mixed Story",
            publishedAt: now,
            url: sharedURL,
            feedID: feed.id
        )
        starredUnread.isStarred = true
        // isRead defaults to false

        let plainRead = Article(
            guid: "shared-777",
            title: "Mixed Story",
            publishedAt: now,
            url: sharedURL,
            feedID: feed.id
        )
        plainRead.isRead = true

        context.insert(starredUnread)
        context.insert(plainRead)
        FeedLocalUnread.set(1, for: feed.id, in: context)
        try context.save()

        _ = DuplicateArticleBackfillManager.run(modelContext: context)

        let survivors = try context.fetch(FetchDescriptor<Article>())
        #expect(survivors.count == 1)
        let survivor = try #require(survivors.first)
        #expect(survivor.isStarred)
        #expect(survivor.isRead)
        #expect(FeedLocalUnread.count(for: feed.id, in: context) == 0)
    }

    @Test func doesNotCollapseDistinctArticles() throws {
        let context = try makeContext()
        let feed = RSSFeed(title: "Feed", url: URL(string: "https://example.com/feed.xml")!)
        context.insert(feed)

        let a = Article(
            guid: "guid-a",
            title: "Story A",
            publishedAt: Date(),
            url: URL(string: "https://example.com/a")!,
            feedID: feed.id
        )
        let b = Article(
            guid: "guid-b",
            title: "Story B",
            publishedAt: Date(),
            url: URL(string: "https://example.com/b")!,
            feedID: feed.id
        )
        context.insert(a)
        context.insert(b)
        try context.save()

        let outcome = DuplicateArticleBackfillManager.run(modelContext: context)

        #expect(outcome.groupsExamined == 0)
        #expect(outcome.duplicatesRemoved == 0)
        #expect(try context.fetch(FetchDescriptor<Article>()).count == 2)
    }

    @Test func isIdempotent() throws {
        let context = try makeContext()
        let feed = RSSFeed(title: "Feed", url: URL(string: "https://example.com/feed.xml")!)
        context.insert(feed)

        let duplicate1 = Article(
            guid: "g1",
            title: "Title",
            publishedAt: Date(),
            url: URL(string: "https://example.com/x")!,
            feedID: feed.id
        )
        let duplicate2 = Article(
            guid: "g1",
            title: "Title",
            publishedAt: Date(),
            url: URL(string: "https://example.com/x")!,
            feedID: feed.id
        )
        context.insert(duplicate1)
        context.insert(duplicate2)
        try context.save()

        _ = DuplicateArticleBackfillManager.run(modelContext: context)
        let secondOutcome = DuplicateArticleBackfillManager.run(modelContext: context)

        #expect(secondOutcome.duplicatesRemoved == 0)
        #expect(try context.fetch(FetchDescriptor<Article>()).count == 1)
    }

    @Test func dedupKeyFallsBackToURLWhenGuidMissing() {
        let url = URL(string: "https://example.com/path?utm_source=newsletter#section")!
        let url2 = URL(string: "https://example.com/path/")! // trailing slash + no query
        #expect(ArticleDedupKey.key(guid: "", url: url, title: "X") == ArticleDedupKey.key(guid: "", url: url2, title: "X"))
    }

    @Test func dedupKeyPrefersQualifiedGuidOverURL() {
        // ARD publishes the same story under tagesschau.de and sportschau.de
        // with a URL-shaped guid that is *not* one of those hosts. The guid
        // is qualified, so it should win.
        let a = URL(string: "https://www.tagesschau.de/inland/story-1.html")!
        let b = URL(string: "https://www.sportschau.de/wintersport/story-1.html")!
        let sharedGuid = "https://www.daserste.de/article/12345"
        #expect(ArticleDedupKey.key(guid: sharedGuid, url: a, title: "A") == ArticleDedupKey.key(guid: sharedGuid, url: b, title: "B"))
    }

    @Test func shortGuidDoesNotCollideAcrossUnrelatedPublishers() {
        // Two completely unrelated feeds both ship a "post-1" guid for
        // their respective first post. Without URL namespacing they would
        // collide and one would be dropped on ingest.
        let aliceFirst = URL(string: "https://alice.example/post/1")!
        let bobFirst = URL(string: "https://bob.example/post/1")!
        #expect(ArticleDedupKey.key(guid: "1", url: aliceFirst, title: "A") != ArticleDedupKey.key(guid: "1", url: bobFirst, title: "B"))
    }

    @Test func isQualifiedGuidRecognisesCommonForms() {
        #expect(ArticleDedupKey.isQualifiedGUID("https://example.com/post/1"))
        #expect(ArticleDedupKey.isQualifiedGUID("urn:uuid:1234"))
        #expect(ArticleDedupKey.isQualifiedGUID("tag:tumblr.com,2007:post-1"))
        #expect(ArticleDedupKey.isQualifiedGUID("post-abc-123-xyz")) // long + has separator
        #expect(ArticleDedupKey.isQualifiedGUID("") == false)
        #expect(ArticleDedupKey.isQualifiedGUID("1") == false)
        #expect(ArticleDedupKey.isQualifiedGUID("post1") == false) // no separator, short
    }
}
