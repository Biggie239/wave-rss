import Testing
import Foundation
import SwiftData
@testable import Wave

/// Unit tests for `ReadingStatsService` — Phase 6 (final) of
/// FeedManager modularisation. Covers:
/// - The pure `detectCategory(feedTitle:)` heuristic with a sweep
///   of representative feed titles per category + the "Sonstiges"
///   fallback
/// - Daily-stats upsert (creates row, increments on second call)
/// - Reading-profile upsert + category accumulation
@MainActor
struct ReadingStatsServiceTests {

    // MARK: - Fixtures

    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingStats.self, ReadingProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func makeFeed(_ ctx: ModelContext, title: String) -> RSSFeed {
        let feed = RSSFeed(title: title, url: URL(string: "https://example.com/\(title)")!)
        ctx.insert(feed)
        return feed
    }

    @discardableResult
    private func makeArticle(
        _ ctx: ModelContext,
        feed: RSSFeed,
        readingMinutes: Int? = nil
    ) -> Article {
        let article = Article(
            guid: UUID().uuidString,
            title: "T",
            publishedAt: Date(),
            url: URL(string: "https://example.com/\(UUID().uuidString)")!,
            feedID: feed.id
        )
        article.estimatedReadingMinutes = readingMinutes
        ctx.insert(article)
        return article
    }

    // MARK: - detectCategory heuristic

    @Test func techCategoryByPublisherKeyword() {
        #expect(ReadingStatsService.detectCategory(feedTitle: "The Verge") == "Technologie")
        #expect(ReadingStatsService.detectCategory(feedTitle: "TechCrunch") == "Technologie")
        #expect(ReadingStatsService.detectCategory(feedTitle: "Ars Technica") == "Technologie")
        #expect(ReadingStatsService.detectCategory(feedTitle: "Wired") == "Technologie")
        #expect(ReadingStatsService.detectCategory(feedTitle: "9to5Mac") == "Technologie")
        #expect(ReadingStatsService.detectCategory(feedTitle: "MacRumors Daily") == "Technologie")
    }

    @Test func newsCategoryByPublisherKeyword() {
        #expect(ReadingStatsService.detectCategory(feedTitle: "BBC News") == "Nachrichten")
        #expect(ReadingStatsService.detectCategory(feedTitle: "Spiegel Online") == "Nachrichten")
        #expect(ReadingStatsService.detectCategory(feedTitle: "Die Zeit") == "Nachrichten")
        #expect(ReadingStatsService.detectCategory(feedTitle: "The Guardian") == "Nachrichten")
        #expect(ReadingStatsService.detectCategory(feedTitle: "NYT Politik") == "Nachrichten")
    }

    // "Nature News" is intentionally not here: `news` hits the Nachrichten
    // list before Wissenschaft is checked, a known list-order behaviour
    // pinned by `categoryListOrderIsStable` below.
    @Test(arguments: [
        ("Smashing Magazine", "Sonstiges"),
        ("UX Collective", "Design"),
        ("Dribbble Shots", "Design"),
        ("Creative Bloq", "Design"),
        ("Nature Magazine", "Wissenschaft"),
        ("NASA", "Wissenschaft"),
        ("Physik Heute", "Wissenschaft"),
        ("Space.com", "Wissenschaft"),
        ("ESPN", "Sport"),
        ("Football Daily", "Sport"),
        ("Fußball Magazin", "Sport"),
        ("NBA Insider", "Sport"),
        ("Variety", "Sonstiges"),
        ("Music Weekly", "Unterhaltung"),
        ("Polygon Gaming", "Unterhaltung"),
        ("Film School Rejects", "Unterhaltung"),
    ])
    func categoryFollowsFeedTitle(title: String, category: String) {
        #expect(ReadingStatsService.detectCategory(feedTitle: title) == category)
    }

    @Test func categoryListOrderIsStable() {
        // The category check order is Tech → News → Design →
        // Science → Sport → Entertainment. Pinning a few specific
        // priority decisions so a future re-ordering would surface
        // as a deliberate behaviour change rather than silent drift.
        #expect(ReadingStatsService.detectCategory(feedTitle: "Nature News") == "Nachrichten")
        #expect(ReadingStatsService.detectCategory(feedTitle: "Apple Sport News") == "Technologie")
    }


    @Test func fallsBackToSonstiges() {
        #expect(ReadingStatsService.detectCategory(feedTitle: "My Personal Blog") == "Sonstiges")
        #expect(ReadingStatsService.detectCategory(feedTitle: "") == "Sonstiges")
        #expect(ReadingStatsService.detectCategory(feedTitle: "🌊 Random feed") == "Sonstiges")
    }

    @Test func isCaseInsensitive() {
        // The heuristic lowercases the title before matching.
        #expect(ReadingStatsService.detectCategory(feedTitle: "WIRED") == "Technologie")
        #expect(ReadingStatsService.detectCategory(feedTitle: "Apple Daily") == "Technologie")
    }

    @Test func techBeatsLaterCategoriesOnAmbiguousMatches() {
        // "post" is a Nachrichten keyword. Order in the keyword list
        // determines which category wins when multiple match — Tech
        // is checked before News, but here the title only carries a
        // News keyword, so it should land in Nachrichten.
        #expect(ReadingStatsService.detectCategory(feedTitle: "Washington Post") == "Nachrichten")
        // Title carries both a Tech keyword (`apple`) and... none
        // else. Tech wins by virtue of being the first list checked.
        #expect(ReadingStatsService.detectCategory(feedTitle: "Apple News") == "Technologie")
    }

    // MARK: - recordReadingStats

    @Test func recordReadingStatsCreatesDailyRow() throws {
        let ctx = try makeModelContext()
        let service = ReadingStatsService(modelContext: ctx)
        let feed = makeFeed(ctx, title: "Test")
        let article = makeArticle(ctx, feed: feed, readingMinutes: 5)
        try ctx.save()

        service.recordReadingStats(for: article)

        let stored = try ctx.fetch(FetchDescriptor<ReadingStats>())
        #expect(stored.count == 1)
        #expect(stored.first?.articlesRead == 1)
        #expect(stored.first?.readingMinutes == 5)
    }

    @Test func recordReadingStatsAccumulatesIntoSameDayRow() throws {
        let ctx = try makeModelContext()
        let service = ReadingStatsService(modelContext: ctx)
        let feed = makeFeed(ctx, title: "Test")
        let a1 = makeArticle(ctx, feed: feed, readingMinutes: 4)
        let a2 = makeArticle(ctx, feed: feed, readingMinutes: 6)
        let a3 = makeArticle(ctx, feed: feed, readingMinutes: nil) // falls back to 1
        try ctx.save()

        service.recordReadingStats(for: a1)
        service.recordReadingStats(for: a2)
        service.recordReadingStats(for: a3)

        let stored = try ctx.fetch(FetchDescriptor<ReadingStats>())
        #expect(stored.count == 1)
        #expect(stored.first?.articlesRead == 3)
        #expect(stored.first?.readingMinutes == 11)
    }

    // MARK: - updateReadingProfile

    @Test func updateReadingProfileCreatesSingletonRow() throws {
        let ctx = try makeModelContext()
        let service = ReadingStatsService(modelContext: ctx)
        let feed = makeFeed(ctx, title: "The Verge")
        let article = makeArticle(ctx, feed: feed)
        try ctx.save()

        service.updateReadingProfile(for: article)

        let stored = try ctx.fetch(FetchDescriptor<ReadingProfile>())
        #expect(stored.count == 1)
        #expect(stored.first?.totalArticlesRead == 1)
        #expect(stored.first?.categoryWeights["Technologie"] == 1.0)
    }

    @Test func updateReadingProfileAccumulatesAcrossArticles() throws {
        let ctx = try makeModelContext()
        let service = ReadingStatsService(modelContext: ctx)
        let techFeed = makeFeed(ctx, title: "Wired")
        let newsFeed = makeFeed(ctx, title: "BBC News")
        let a1 = makeArticle(ctx, feed: techFeed)
        let a2 = makeArticle(ctx, feed: techFeed)
        let a3 = makeArticle(ctx, feed: newsFeed)
        try ctx.save()

        service.updateReadingProfile(for: a1)
        service.updateReadingProfile(for: a2)
        service.updateReadingProfile(for: a3)

        let stored = try ctx.fetch(FetchDescriptor<ReadingProfile>())
        #expect(stored.count == 1)
        #expect(stored.first?.totalArticlesRead == 3)
        #expect(stored.first?.categoryWeights["Technologie"] == 2.0)
        #expect(stored.first?.categoryWeights["Nachrichten"] == 1.0)
    }

    @Test func updateReadingProfileSkipsCategoryWhenFeedMissing() throws {
        // If feedID resolves to nothing (orphan article), the
        // implementation skips the category recording — but currently
        // STILL creates the profile row. The profile.recordReading
        // call only fires when the feed lookup succeeds, so the
        // category-weights map stays empty.
        let ctx = try makeModelContext()
        let service = ReadingStatsService(modelContext: ctx)
        let article = Article(
            guid: UUID().uuidString,
            title: "Orphan",
            publishedAt: Date(),
            url: URL(string: "https://example.com/orphan")!,
            feedID: UUID()  // not in the store
        )
        ctx.insert(article)
        try ctx.save()

        service.updateReadingProfile(for: article)

        let stored = try ctx.fetch(FetchDescriptor<ReadingProfile>())
        #expect(stored.count == 1)
        #expect(stored.first?.totalArticlesRead == 0)
        #expect(stored.first?.categoryWeights.isEmpty ?? false)
    }
}
