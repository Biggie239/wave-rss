import Testing
import Foundation
import SwiftData
@testable import Wave

/// The digest's real entry point: SwiftData candidates, stored edition and
/// the pure composer together (review of PR #173).
@MainActor
struct DailyDigestModelTests {

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    @MainActor
    private struct Fixture {
        let container: ModelContainer
        let context: ModelContext
        let store: DailyDigestStore
        let suiteName: String

        func tearDown() {
            store.defaults.removePersistentDomain(forName: suiteName)
        }
    }

    private func makeFixture() throws -> Fixture {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let suiteName = "DailyDigestModelTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        return Fixture(
            container: container,
            context: ModelContext(container),
            store: DailyDigestStore(defaults: defaults),
            suiteName: suiteName
        )
    }

    private func makeFeed(_ title: String, in context: ModelContext, folder: Folder? = nil, showInHome: Bool = true) throws -> RSSFeed {
        let feed = RSSFeed(title: title, url: try #require(URL(string: "https://\(UUID().uuidString).example/feed")), folder: folder)
        feed.showInHome = showInHome
        context.insert(feed)
        return feed
    }

    @discardableResult
    private func makeArticle(feed: RSSFeed?, minutesAgo: Double, in context: ModelContext, isRead: Bool = false) throws -> Article {
        let id = UUID()
        let article = Article(
            guid: "https://articles.example/\(id.uuidString)",
            title: "Article \(id.uuidString)",
            publishedAt: now.addingTimeInterval(-minutesAgo * 60),
            url: try #require(URL(string: "https://articles.example/\(id.uuidString)")),
            feedID: feed?.id
        )
        article.id = id
        article.isRead = isRead
        context.insert(article)
        return article
    }

    private func digestArticles(_ model: DailyDigestModel) -> Set<UUID> {
        Set(model.edition?.layout.articleIDs ?? [])
    }

    // MARK: - Candidate selection against the store

    @Test func folderArticleSurvivesManyNewerArticlesOutsideTheFolder() throws {
        let fixture = try makeFixture()
        defer { fixture.tearDown() }
        let folder = Folder(name: "Tech")
        fixture.context.insert(folder)
        let inside = try makeFeed("Inside", in: fixture.context, folder: folder)
        let outside = try makeFeed("Outside", in: fixture.context)
        for minute in 0..<650 {
            try makeArticle(feed: outside, minutesAgo: Double(minute), in: fixture.context)
        }
        let wanted = try makeArticle(feed: inside, minutesAgo: 700, in: fixture.context)
        try fixture.context.save()
        fixture.store.source = .folder(folder.id)

        let model = DailyDigestModel(store: fixture.store)
        model.load(context: fixture.context, feeds: [inside, outside], now: now)

        #expect(model.source == .folder(folder.id))
        #expect(digestArticles(model) == [wanted.id])
    }

    @Test func quietFeedIsRepresentedBesideAProlificFeed() throws {
        let fixture = try makeFixture()
        defer { fixture.tearDown() }
        let loud = try makeFeed("Loud", in: fixture.context)
        let quiet = try makeFeed("Quiet", in: fixture.context)
        for minute in 0..<650 {
            try makeArticle(feed: loud, minutesAgo: Double(minute), in: fixture.context)
        }
        let quietArticle = try makeArticle(feed: quiet, minutesAgo: 900, in: fixture.context)
        try fixture.context.save()

        let model = DailyDigestModel(store: fixture.store)
        model.load(context: fixture.context, feeds: [loud, quiet], now: now)

        #expect(digestArticles(model).count == DailyDigestComposer.maxArticles)
        #expect(digestArticles(model).contains(quietArticle.id))
        #expect(model.edition?.sourceCount == 2)
    }

    @Test func hiddenFeedsFutureDatesReadAndOldArticlesStayOut() throws {
        let fixture = try makeFixture()
        defer { fixture.tearDown() }
        let visible = try makeFeed("Visible", in: fixture.context)
        let hidden = try makeFeed("Hidden", in: fixture.context, showInHome: false)
        let wanted = try makeArticle(feed: visible, minutesAgo: 30, in: fixture.context)
        let orphan = try makeArticle(feed: nil, minutesAgo: 40, in: fixture.context)
        try makeArticle(feed: hidden, minutesAgo: 5, in: fixture.context)
        try makeArticle(feed: visible, minutesAgo: -180, in: fixture.context)
        try makeArticle(feed: visible, minutesAgo: 10, in: fixture.context, isRead: true)
        try makeArticle(feed: visible, minutesAgo: 25 * 60, in: fixture.context)
        try fixture.context.save()

        let model = DailyDigestModel(store: fixture.store)
        model.load(context: fixture.context, feeds: [visible, hidden], now: now)

        #expect(digestArticles(model) == [wanted.id, orphan.id])
    }

    // MARK: - Stored edition

    @Test func freshEditionIsRestoredUnchangedEvenAfterReading() throws {
        let fixture = try makeFixture()
        defer { fixture.tearDown() }
        let feed = try makeFeed("Feed", in: fixture.context)
        let first = try makeArticle(feed: feed, minutesAgo: 10, in: fixture.context)
        let second = try makeArticle(feed: feed, minutesAgo: 20, in: fixture.context)
        try fixture.context.save()

        let builder = DailyDigestModel(store: fixture.store)
        builder.load(context: fixture.context, feeds: [feed], now: now)
        let built = try #require(builder.edition)

        first.isRead = true
        let late = try makeArticle(feed: feed, minutesAgo: 1, in: fixture.context)
        try fixture.context.save()

        let reopened = DailyDigestModel(store: fixture.store)
        reopened.load(context: fixture.context, feeds: [feed], now: now.addingTimeInterval(3600))

        #expect(reopened.edition == built)
        #expect(digestArticles(reopened) == [first.id, second.id])
        #expect(digestArticles(reopened).contains(late.id) == false)
        #expect(reopened.unreadCount == 1)
    }

    @Test func editionWhoseArticlesAreAllGoneIsRebuiltAndSaved() throws {
        let fixture = try makeFixture()
        defer { fixture.tearDown() }
        let feed = try makeFeed("Feed", in: fixture.context)
        let fresh = try makeArticle(feed: feed, minutesAgo: 5, in: fixture.context)
        try fixture.context.save()
        fixture.store.save(DailyDigestEdition(
            createdAt: now.addingTimeInterval(-3600),
            source: .all,
            layout: DailyDigestLayout(cover: UUID(), top: [UUID()], blocks: [.briefs([UUID()])]),
            sourceCount: 1
        ))

        let model = DailyDigestModel(store: fixture.store)
        model.load(context: fixture.context, feeds: [feed], now: now)

        #expect(digestArticles(model) == [fresh.id])
        #expect(model.edition?.createdAt == now)
        #expect(fixture.store.loadEdition() == model.edition)
    }

    @Test func partlyPrunedEditionKeepsTheRestAndPersistsIt() throws {
        let fixture = try makeFixture()
        defer { fixture.tearDown() }
        let feed = try makeFeed("Feed", in: fixture.context)
        let kept = try makeArticle(feed: feed, minutesAgo: 5, in: fixture.context)
        try fixture.context.save()
        let createdAt = now.addingTimeInterval(-3600)
        fixture.store.save(DailyDigestEdition(
            createdAt: createdAt,
            source: .all,
            layout: DailyDigestLayout(cover: nil, top: [kept.id, UUID()], blocks: []),
            sourceCount: 1
        ))

        let model = DailyDigestModel(store: fixture.store)
        model.load(context: fixture.context, feeds: [feed], now: now)

        #expect(model.edition?.createdAt == createdAt)
        #expect(model.edition?.layout.top == [kept.id])
        #expect(fixture.store.loadEdition()?.layout.top == [kept.id])
    }

    @Test func expiredEditionIsRebuilt() throws {
        let fixture = try makeFixture()
        defer { fixture.tearDown() }
        let feed = try makeFeed("Feed", in: fixture.context)
        let old = try makeArticle(feed: feed, minutesAgo: 26 * 60, in: fixture.context)
        let fresh = try makeArticle(feed: feed, minutesAgo: 5, in: fixture.context)
        try fixture.context.save()
        fixture.store.save(DailyDigestEdition(
            createdAt: now.addingTimeInterval(-25 * 3600),
            source: .all,
            layout: DailyDigestLayout(cover: nil, top: [old.id], blocks: []),
            sourceCount: 1
        ))

        let model = DailyDigestModel(store: fixture.store)
        model.load(context: fixture.context, feeds: [feed], now: now)

        #expect(digestArticles(model) == [fresh.id])
    }
}
