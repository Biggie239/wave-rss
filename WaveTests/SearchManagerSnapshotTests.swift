import Testing
import Foundation
import SwiftData
@testable import Wave

/// Tests for `SearchManager` covering two layers:
///
/// 1. `filterAndScore` — the off-main, value-type pass that re-narrows
///    the SQL `localizedStandardContains` candidate set to byte-identical
///    legacy text-match semantics, applies every secondary filter
///    dimension (feed / folder / read-status / starred / downloaded /
///    date-range), then caps at 200 results and computes highlight
///    ranges. No SwiftData ModelContext required.
///
/// 2. End-to-end `search(query:filters:)` against an in-memory
///    `ModelContainer` fixture — pins correctness across every filter
///    dimension via the real fetch path. After the Codex follow-up on
///    PR #20, the `#Predicate` carries only the text-OR (the four-column
///    OR across title / summary / fullContent / author) and `fetchLimit`
///    is dropped entirely; every secondary filter runs in the in-memory
///    pass. Without `fetchLimit` the row-loss hazard Codex flagged
///    cannot occur — the in-memory pass narrows from the complete
///    text-matched set, never from a publishedAt-ordered truncation.
///
/// The rationale for keeping only the text-OR in SQL and dropping
/// `fetchLimit` is documented at the predicate construction site in
/// `Wave/Managers/SearchManager.swift`.
struct SearchManagerSnapshotTests {

    // MARK: - Fixtures (filterAndScore tests)

    private static let feedAID = UUID()

    private func snap(
        _ title: String,
        summary: String? = nil,
        fullContent: String? = nil,
        author: String? = nil,
        isRead: Bool = false,
        isStarred: Bool = false,
        isDownloaded: Bool = false,
        publishedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        feedID: UUID? = nil
    ) -> ArticleSearchSnapshot {
        ArticleSearchSnapshot(
            articleID: UUID(),
            title: title,
            summary: summary,
            fullContent: fullContent,
            author: author,
            isRead: isRead,
            isStarred: isStarred,
            isDownloaded: isDownloaded,
            publishedAt: publishedAt,
            feedID: feedID
        )
    }


    // MARK: - Two-phase candidate merge (Codex P1 on PR #43)

    @Test func mergeORsFullContentFlagOnLightSQLOverlap() {
        let id = UUID()
        let light = ArticleSearchSnapshot(
            articleID: id,
            title: "Café review",
            publishedAt: Date(timeIntervalSince1970: 1_700_000_000),
            feedID: Self.feedAID
        )
        let full = ArticleSearchSnapshot(
            articleID: id,
            title: "Café review",
            matchedFullContentInSQL: true,
            publishedAt: Date(timeIntervalSince1970: 1_700_000_000),
            feedID: Self.feedAID
        )
        let merged = SearchManager.mergeCandidateSnapshots(light: [light], fullContentMatched: [full])
        #expect(merged.count == 1)
        #expect(merged[0].matchedFullContentInSQL)

        let scored = SearchManager.filterAndScore(
            snapshots: merged,
            lowercaseQuery: "cafe",
            feedSnapshot: FeedSearchSnapshot()
        )
        #expect(scored.count == 1)
    }

    @Test func mergeSortsGloballyBeforeCap() {
        let olderLight = (0..<201).map { i in
            ArticleSearchSnapshot(
                articleID: UUID(),
                title: "needle light \(i)",
                publishedAt: Date(timeIntervalSince1970: 1_600_000_000 + Double(i)),
                feedID: Self.feedAID
            )
        }
        let newerFull = ArticleSearchSnapshot(
            articleID: UUID(),
            title: "unrelated title",
            matchedFullContentInSQL: true,
            publishedAt: Date(timeIntervalSince1970: 1_900_000_000),
            feedID: Self.feedAID
        )
        let merged = SearchManager.mergeCandidateSnapshots(
            light: olderLight,
            fullContentMatched: [newerFull]
        )
        #expect(merged.first?.articleID == newerFull.articleID)

        let scored = SearchManager.filterAndScore(
            snapshots: merged,
            lowercaseQuery: "needle",
            feedSnapshot: FeedSearchSnapshot()
        )
        // Light titles contain "needle"; fullContent-only flag also matches without
        // title "needle" — wait, filterAndScore matches title "unrelated" for "needle"? No.
        // matchedFullContentInSQL returns true regardless of query content in the flag check.
        // So newerFull is kept. Cap is 200: 201 light + 1 full = 202 matched → 200 kept.
        #expect(scored.count == 200)
        #expect(scored.first?.articleID == newerFull.articleID)
    }

    // MARK: - Match Sources (title / summary / fullContent / author)

    @Test func matchesQueryInTitle() {
        let s = [snap("Swift concurrency basics", feedID: Self.feedAID)]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "swift", feedSnapshot: FeedSearchSnapshot())
        #expect(r.count == 1)
        #expect(r.first?.titleMatches.count == 1)
    }

    @Test func matchesQueryInSummary() {
        let s = [snap("Title", summary: "Deep dive into actors", feedID: Self.feedAID)]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "actors", feedSnapshot: FeedSearchSnapshot())
        #expect(r.count == 1)
        #expect(r.first?.summaryMatches.count == 1)
    }

    @Test func matchesQueryInFullContent() {
        let s = [snap("Title", fullContent: "Apple's keynote announced new APIs", feedID: Self.feedAID)]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "keynote", feedSnapshot: FeedSearchSnapshot())
        #expect(r.count == 1)
    }

    @Test func matchesFullContentViaSQLFlagWithoutBlob() {
        let s = [
            ArticleSearchSnapshot(
                articleID: UUID(),
                title: "Title",
                matchedFullContentInSQL: true,
                feedID: Self.feedAID
            )
        ]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "keynote", feedSnapshot: FeedSearchSnapshot())
        #expect(r.count == 1)
    }

    @Test func matchesQueryInAuthor() {
        let s = [snap("Title", author: "Federico Viticci", feedID: Self.feedAID)]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "viticci", feedSnapshot: FeedSearchSnapshot())
        #expect(r.count == 1)
    }

    @Test func caseInsensitiveMatch() {
        let s = [snap("Vorschau auf iOS 26", feedID: Self.feedAID)]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "vorschau", feedSnapshot: FeedSearchSnapshot())
        #expect(r.count == 1)
    }

    @Test func noMatchReturnsEmpty() {
        let s = [snap("Unrelated", feedID: Self.feedAID)]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "missing", feedSnapshot: FeedSearchSnapshot())
        #expect(r.isEmpty)
    }

    // MARK: - Highlight ranges

    @Test func titleMatchesProduceMultipleRangesForRepeatedQuery() {
        let s = [snap("foo bar foo baz foo", feedID: Self.feedAID)]
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "foo", feedSnapshot: FeedSearchSnapshot())
        #expect(r.first?.titleMatches.count == 3)
    }

    // MARK: - Cap

    @Test func resultCapAt200() {
        let s = (0..<300).map { _ in snap("matching", feedID: Self.feedAID) }
        let r = SearchManager.filterAndScore(snapshots: s, lowercaseQuery: "matching", feedSnapshot: FeedSearchSnapshot())
        #expect(r.count == 200)
    }

    // MARK: - End-to-end fixture helpers

    /// Build a ModelContainer with a custom feed→folder topology and
    /// articles attached by `feedID`. Caller controls every field per
    /// article so each filter-dimension test pins exactly its concern.
    @MainActor
    private struct E2EFixture {
        let manager: SearchManager
        let context: ModelContext
        let feedIDByName: [String: UUID]
        let folderIDByName: [String: UUID]
    }

    @MainActor
    private func makeE2EFixture(
        folders: [String] = [],
        feeds: [(name: String, folder: String?)] = [],
        articles: [(
            title: String,
            summary: String?,
            fullContent: String?,
            author: String?,
            isRead: Bool,
            isStarred: Bool,
            isDownloaded: Bool,
            publishedAt: Date,
            feedName: String?
        )]
    ) throws -> E2EFixture {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        var folderByName: [String: Folder] = [:]
        for name in folders {
            let folder = Folder(name: name)
            context.insert(folder)
            folderByName[name] = folder
        }

        var feedByName: [String: RSSFeed] = [:]
        for spec in feeds {
            let feed = RSSFeed(
                title: spec.name,
                url: URL(string: "https://example.com/\(spec.name)")!,
                folder: spec.folder.flatMap { folderByName[$0] }
            )
            context.insert(feed)
            feedByName[spec.name] = feed
        }

        for spec in articles {
            let feedID = spec.feedName.flatMap { feedByName[$0]?.id }
            let a = Article(
                guid: UUID().uuidString,
                title: spec.title,
                author: spec.author,
                publishedAt: spec.publishedAt,
                url: URL(string: "https://example.com/")!,
                summary: spec.summary,
                feedID: feedID
            )
            a.fullContent = spec.fullContent
            a.isRead = spec.isRead
            a.isStarred = spec.isStarred
            a.isDownloaded = spec.isDownloaded
            context.insert(a)
        }
        try context.save()

        return E2EFixture(
            manager: SearchManager(modelContext: context),
            context: context,
            feedIDByName: feedByName.mapValues { $0.id },
            folderIDByName: folderByName.mapValues { $0.id }
        )
    }

    @MainActor
    private func article(
        _ title: String,
        feedName: String? = nil,
        isRead: Bool = false,
        isStarred: Bool = false,
        isDownloaded: Bool = false,
        publishedAt: Date = Date(timeIntervalSince1970: 1_700_000_000),
        summary: String? = nil,
        fullContent: String? = nil,
        author: String? = nil
    ) -> (
        title: String, summary: String?, fullContent: String?, author: String?,
        isRead: Bool, isStarred: Bool, isDownloaded: Bool, publishedAt: Date, feedName: String?
    ) {
        (title, summary, fullContent, author, isRead, isStarred, isDownloaded, publishedAt, feedName)
    }


    @MainActor
    @Test func _search_overlapDiacriticLightAndFullContentKeepsHit() async throws {
        // Light SQL matches title "Café" for query "cafe" (diacritic-insensitive);
        // legacy re-narrow would drop it; fullContent contains ASCII "cafe".
        // Bug: skipping phase-B duplicates dropped the article entirely.
        let fix = try makeE2EFixture(
            feeds: [(name: "f1", folder: nil)],
            articles: [
                article(
                    "Café review",
                    feedName: "f1",
                    fullContent: "This cafe serves excellent espresso."
                )
            ]
        )
        let results = await fix.manager.search(query: "cafe")
        #expect(results.map { $0.article.title } == ["Café review"])
    }

    @MainActor
    @Test func _search_newerFullContentOnlySurvivesCapAgainstManyOlderLightHits() async throws {
        let base = Date(timeIntervalSince1970: 1_600_000_000)
        var articles = (0..<201).map { i in
            article(
                "needle light \(i)",
                feedName: "f1",
                publishedAt: base.addingTimeInterval(TimeInterval(i))
            )
        }
        articles.append(
            article(
                "unrelated title",
                feedName: "f1",
                publishedAt: Date(timeIntervalSince1970: 1_900_000_000),
                fullContent: "body with needle in full content only"
            )
        )
        let fix = try makeE2EFixture(
            feeds: [(name: "f1", folder: nil)],
            articles: articles
        )
        let results = await fix.manager.search(query: "needle")
        #expect(results.count == 200)
        #expect(results.first?.article.title == "unrelated title")
    }

    // MARK: - Match-semantics preservation (SQLite prefilter + in-memory re-narrow)

    @MainActor
    @Test func _search_findsNeedleAnywhereInFullContent() async throws {
        let leading = String(repeating: "x", count: 20_000)
        let body = leading + " needle " + String(repeating: "y", count: 500)
        let fix = try makeE2EFixture(
            feeds: [(name: "f1", folder: nil)],
            articles: [article("Title", feedName: "f1", fullContent: body)]
        )

        let results = await fix.manager.search(query: "needle")
        #expect(results.count == 1)
    }

    @MainActor
    @Test func _search_preservesByteIdenticalCaseAndDiacriticMatching() async throws {
        let fix = try makeE2EFixture(
            feeds: [(name: "f1", folder: nil)],
            articles: [
                article("Café review", feedName: "f1"),
                article("cafe break", feedName: "f1")
            ]
        )

        let lowerCafe = await fix.manager.search(query: "cafe")
        #expect(lowerCafe.map { $0.article.title } == ["cafe break"])

        let withAcute = await fix.manager.search(query: "café")
        #expect(withAcute.map { $0.article.title } == ["Café review"])

        let upperCafe = await fix.manager.search(query: "CAFE")
        #expect(upperCafe.map { $0.article.title } == ["cafe break"])
    }

    @MainActor
    @Test func _search_byteIdenticalSubstringNoFalsePositives() async throws {
        let fix = try makeE2EFixture(
            feeds: [(name: "f1", folder: nil)],
            articles: [
                article("Foobar", feedName: "f1"),
                article("Bar", feedName: "f1")
            ]
        )

        let oba = await fix.manager.search(query: "oba")
        #expect(oba.map { $0.article.title } == ["Foobar"])

        let foo = await fix.manager.search(query: "Foo")
        #expect(foo.map { $0.article.title } == ["Foobar"])
    }

    // MARK: - All-filters-in-SQL: per-dimension correctness pins

    @MainActor
    @Test func _search_feedFilter_returnsOnlyArticlesFromSelectedFeed() async throws {
        let fix = try makeE2EFixture(
            feeds: [
                (name: "fA", folder: nil),
                (name: "fB", folder: nil)
            ],
            articles: [
                article("needle one", feedName: "fA"),
                article("needle two", feedName: "fA"),
                article("needle three", feedName: "fB"),
                article("needle four", feedName: "fB")
            ]
        )
        let feeds = try fix.context.fetch(FetchDescriptor<RSSFeed>())
        let feedA = try #require(feeds.first { $0.title == "fA" })

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(feed: feedA)
        )
        #expect(Set(results.map { $0.article.title }) == ["needle one", "needle two"])
    }

    @MainActor
    @Test func _search_folderFilter_returnsOnlyArticlesFromFeedsInFolder() async throws {
        let fix = try makeE2EFixture(
            folders: ["work", "fun"],
            feeds: [
                (name: "fA", folder: "work"),
                (name: "fB", folder: "work"),
                (name: "fC", folder: "fun")
            ],
            articles: [
                article("needle A", feedName: "fA"),
                article("needle B", feedName: "fB"),
                article("needle C", feedName: "fC")
            ]
        )
        let folders = try fix.context.fetch(FetchDescriptor<Folder>())
        let workFolder = try #require(folders.first { $0.name == "work" })

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(folder: workFolder)
        )
        #expect(Set(results.map { $0.article.title }) == ["needle A", "needle B"])
    }

    @MainActor
    @Test func _search_unreadFilter_dropsReadArticles() async throws {
        let fix = try makeE2EFixture(
            feeds: [(name: "fA", folder: nil)],
            articles: [
                article("needle read", feedName: "fA", isRead: true),
                article("needle unread", feedName: "fA", isRead: false)
            ]
        )

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(readStatus: .unread)
        )
        #expect(results.map { $0.article.title } == ["needle unread"])
    }

    @MainActor
    @Test func _search_readFilter_dropsUnreadArticles() async throws {
        let fix = try makeE2EFixture(
            feeds: [(name: "fA", folder: nil)],
            articles: [
                article("needle read", feedName: "fA", isRead: true),
                article("needle unread", feedName: "fA", isRead: false)
            ]
        )

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(readStatus: .read)
        )
        #expect(results.map { $0.article.title } == ["needle read"])
    }

    @MainActor
    @Test func _search_starredOnlyFilter_dropsUnstarred() async throws {
        let fix = try makeE2EFixture(
            feeds: [(name: "fA", folder: nil)],
            articles: [
                article("needle star", feedName: "fA", isStarred: true),
                article("needle plain", feedName: "fA", isStarred: false)
            ]
        )

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(starredOnly: true)
        )
        #expect(results.map { $0.article.title } == ["needle star"])
    }

    @MainActor
    @Test func _search_downloadedOnlyFilter_dropsNonDownloaded() async throws {
        let fix = try makeE2EFixture(
            feeds: [(name: "fA", folder: nil)],
            articles: [
                article("needle cached", feedName: "fA", isDownloaded: true),
                article("needle remote", feedName: "fA", isDownloaded: false)
            ]
        )

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(downloadedOnly: true)
        )
        #expect(results.map { $0.article.title } == ["needle cached"])
    }

    @MainActor
    @Test func _search_dateRangeToday_keepsOnlyTodayArticles() async throws {
        let now = Date()
        let yesterday = now.addingTimeInterval(-86400)
        let fix = try makeE2EFixture(
            feeds: [(name: "fA", folder: nil)],
            articles: [
                article("needle today", feedName: "fA", publishedAt: now),
                article("needle yesterday", feedName: "fA", publishedAt: yesterday)
            ]
        )

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(dateRange: .today)
        )
        #expect(results.map { $0.article.title } == ["needle today"])
    }

    // MARK: - Combined filters

    @MainActor
    @Test func _search_combinedFeedReadDateFilters_intersectAllDimensions() async throws {
        let now = Date()
        let yesterday = now.addingTimeInterval(-86400)
        let fix = try makeE2EFixture(
            feeds: [
                (name: "fA", folder: nil),
                (name: "fB", folder: nil)
            ],
            articles: [
                article("needle keep", feedName: "fA", isRead: false, publishedAt: now),
                article("needle wrong_feed", feedName: "fB", isRead: false, publishedAt: now),
                article("needle wrong_read", feedName: "fA", isRead: true, publishedAt: now),
                article("needle wrong_date", feedName: "fA", isRead: false, publishedAt: yesterday)
            ]
        )
        let feeds = try fix.context.fetch(FetchDescriptor<RSSFeed>())
        let feedA = try #require(feeds.first { $0.title == "fA" })

        let results = await fix.manager.search(
            query: "needle",
            filters: SearchFilters(feed: feedA, readStatus: .unread, dateRange: .today)
        )
        #expect(results.map { $0.article.title } == ["needle keep"])
    }

    // MARK: - SearchResult identity

    @MainActor
    @Test func _searchResultId_matchesArticleAndIsStableAcrossRebuild() async throws {
        let fix = try makeE2EFixture(
            feeds: [(name: "fA", folder: nil)],
            articles: [article("stable id needle", feedName: "fA")]
        )
        let first = await fix.manager.search(query: "needle")
        let second = await fix.manager.search(query: "needle")
        let articleID = try #require(first.first?.article.id)
        #expect(first.first?.id == articleID)
        #expect(second.first?.id == articleID)
        #expect(first.first?.id == second.first?.id)
    }
}
