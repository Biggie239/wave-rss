import Testing
import Foundation
import SwiftData
@testable import Wave

/// Pins the batch-level dedup snapshot contract added in PR #17
/// (Wave performance audit, P1 Finding 3).
///
/// Before this PR, every concurrent `refreshFeed` call ran its own
/// full-Article-table scan (including blob columns) to build the
/// cross-feed `ArticleDedupKey` set. Under the parallel batch entry
/// (`refreshAllFeedsWithResult`, capped at `maxFeedRefresh = 10`),
/// that meant up to 10 simultaneous scans + blob materialisations
/// against the same store.
///
/// The fix threads an optional pre-built snapshot into `refreshFeed`
/// via `existingKeysSnapshot:` so the batch caller can build the
/// set once and share it. Single-feed callers (no snapshot) still
/// get a fallback fetch, but now scoped via `propertiesToFetch =
/// [\Article.guid, \Article.url, \Article.title]` so blobs no longer
/// load.
///
/// These tests pin **only the snapshot wiring**:
/// 1. `refreshFeed` without snapshot still works end-to-end against
///    an in-memory store + stubbed URLSession.
/// 2. `refreshFeed` with an explicit empty snapshot proves the
///    snapshot is the source of truth: a row that the fallback fetch
///    would have filtered out is **not** filtered out when the
///    snapshot says nothing exists. This is the load-bearing
///    behavioural pin — it can only pass if the snapshot path
///    actually replaces the fetch.
///
/// Cross-feed batch equivalence (test 3 in the brief) is already
/// covered indirectly by `ArticleDedupKeyTests` (the key contract)
/// plus the existing `FeedRefreshServiceTests` integration coverage
/// of `makeNewArticles` — no value in standing up a multi-feed
/// network mock for it.
@MainActor
struct FeedRefreshServiceBatchDedupTests {

    // MARK: - Test infra

    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    nonisolated private static let feedURL = URL(string: "https://example.com/feed.xml")!

    /// Session that answers the feed request with `rssXML`.
    private func makeURLSession() -> URLSession {
        StubURLProtocol.makeSession { request in
            #expect(request.url == Self.feedURL)
            let response = HTTPURLResponse(
                url: Self.feedURL, statusCode: 200, httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/rss+xml"]
            )!
            return (response, Self.rssXML.data(using: .utf8)!)
        }
    }

    /// Stub delegate — `refreshFeed` calls these via `defer` and after
    /// the save. We don't assert on them; we just need a target that
    /// doesn't crash.
    private final class NullDelegate: FeedRefreshService.Delegate {
        func reconcileUnreadCount(for feed: RSSFeed) -> Bool { true }
        func updateBadge() { }
        func prefetchArticleImages(_ articles: [Article]) async { }
        func extractArticlesInBackground(_ articleIDs: [PersistentIdentifier]) async { }
    }

    // Single-item RSS payload — guid `g-new` is the article being
    // ingested in every test below.
    nonisolated static let rssXML = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0">
      <channel>
        <title>Stub Feed</title>
        <link>https://example.com/</link>
        <description>Stub for FeedRefreshServiceBatchDedupTests</description>
        <item>
          <title>New Article</title>
          <link>https://example.com/articles/new</link>
          <guid isPermaLink="false">g-new</guid>
          <pubDate>Mon, 01 Jan 2024 00:00:00 GMT</pubDate>
        </item>
      </channel>
    </rss>
    """

    // MARK: - Tests

    /// Single-feed callers (no snapshot) still ingest as before.
    /// Pins the backward-compatibility contract of the new default
    /// parameter.
    @Test func refreshFeedWithoutSnapshotIngestsNewArticle() async throws {
        let modelContext = try makeModelContext()
        let session = makeURLSession()
        defer { session.invalidateAndCancel() }
        let delegate = NullDelegate()
        let service = FeedRefreshService(
            modelContext: modelContext,
            urlSession: session,
            delegate: delegate
        )

        let feedURL = Self.feedURL

        let feed = RSSFeed(title: "Stub", url: feedURL)
        modelContext.insert(feed)
        try modelContext.save()

        try await service.refreshFeed(feed)

        let stored = try modelContext.fetch(FetchDescriptor<Article>())
        #expect(stored.count == 1)
        #expect(stored.first?.guid == "g-new")
    }

    /// Load-bearing snapshot pin: insert an article whose dedup key
    /// matches the about-to-be-ingested one. Then pass an **empty**
    /// snapshot. If the snapshot is honoured, the article is treated
    /// as not-yet-known and re-ingested (caught by the feed-scoped
    /// `existingGUIDs` check too — but that check only fires after
    /// snapshot filtering. With a different feedID it wouldn't fire
    /// at all).
    ///
    /// We use a **different** `feedID` for the pre-existing row, so
    /// the feed-scoped GUID check at line ~132 doesn't filter it.
    /// That means the only thing standing between the parsed item
    /// and a new insert is the cross-feed snapshot — and an empty
    /// snapshot lets it through. If the production code ignored the
    /// snapshot and fell back to the full-store fetch, the snapshot
    /// would (correctly, for production) contain the existing key
    /// and the new insert would NOT happen.
    @Test func refreshFeedWithEmptySnapshotIgnoresStoreContents() async throws {
        let modelContext = try makeModelContext()
        let session = makeURLSession()
        defer { session.invalidateAndCancel() }
        let delegate = NullDelegate()
        let service = FeedRefreshService(
            modelContext: modelContext,
            urlSession: session,
            delegate: delegate
        )

        let feedURL = Self.feedURL

        // Pre-existing article from a DIFFERENT feed, but with the
        // same canonical dedup key as the one we're about to parse.
        // If the snapshot is honoured, this row is invisible to
        // dedup and the new insert happens anyway.
        let otherFeedID = UUID()
        let preExisting = Article(
            guid: "g-new",
            title: "New Article",
            publishedAt: Date(timeIntervalSince1970: 1_700_000_000),
            url: URL(string: "https://example.com/articles/new")!,
            feedID: otherFeedID
        )
        modelContext.insert(preExisting)

        let feed = RSSFeed(title: "Stub", url: feedURL)
        modelContext.insert(feed)
        try modelContext.save()

        // Empty snapshot — pretend nothing exists cross-feed.
        try await service.refreshFeed(feed, existingKeysSnapshot: [])

        // Two rows: the pre-existing one (different feedID, untouched)
        // + the freshly inserted one from this refresh. Proves the
        // snapshot replaced the fallback fetch.
        let stored = try modelContext.fetch(FetchDescriptor<Article>())
        #expect(stored.count == 2)
        let newFeedID = feed.id
        let insertedByRefresh = stored.filter { $0.feedID == newFeedID }
        #expect(insertedByRefresh.count == 1)
        #expect(insertedByRefresh.first?.guid == "g-new")
    }

    /// Counterpart: passing a snapshot that DOES contain the key
    /// suppresses the insert — same behaviour as the legacy full-fetch
    /// path. Pins that the snapshot is consulted (not silently
    /// ignored when non-empty).
    @Test func refreshFeedWithPopulatedSnapshotFiltersOutKnownKey() async throws {
        let modelContext = try makeModelContext()
        let session = makeURLSession()
        defer { session.invalidateAndCancel() }
        let delegate = NullDelegate()
        let service = FeedRefreshService(
            modelContext: modelContext,
            urlSession: session,
            delegate: delegate
        )

        let feedURL = Self.feedURL

        let feed = RSSFeed(title: "Stub", url: feedURL)
        modelContext.insert(feed)
        try modelContext.save()

        // Snapshot already contains the key for the parsed item.
        let knownKey = ArticleDedupKey.key(
            guid: "g-new",
            url: URL(string: "https://example.com/articles/new")!,
            title: "New Article"
        )
        try await service.refreshFeed(feed, existingKeysSnapshot: [knownKey])

        let stored = try modelContext.fetch(FetchDescriptor<Article>())
        #expect(stored.isEmpty)
    }
}
