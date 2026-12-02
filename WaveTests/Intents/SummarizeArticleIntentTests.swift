import Testing
import Foundation
import SwiftData
@testable import Wave

// MARK: - Fake HTMLFetcher for deadline tests

/// A fake `HTMLFetching` implementation that sleeps for `delay` before
/// returning, used to exercise the extraction-deadline race without real
/// networking. Conforms to `Sendable` — no mutable state.
struct SlowHTMLFetcher: HTMLFetching {
    let delay: Duration

    init(delay: Duration = .seconds(60)) {
        self.delay = delay
    }

    func fetch(_ url: URL, timeout: TimeInterval) async throws -> (html: String, finalURL: URL) {
        // Honour cancellation: Task.sleep throws CancellationError when the
        // task is cancelled, which is what we want the deadline race to trigger.
        try await Task.sleep(for: delay)
        return ("<html><body>slow</body></html>", url)
    }
}

// MARK: - Stub summarizer

/// Synchronously returns a fixed `ArticleSummaryResult`.
/// No FoundationModels, no SwiftData, no MainActor dependency.
actor StubSummarizer: ArticleSummarizing {

    private let stubbedResult: Result<ArticleSummaryResult, Error>

    init(result: ArticleSummaryResult) {
        self.stubbedResult = .success(result)
    }

    init(throwing error: Error) {
        self.stubbedResult = .failure(error)
    }

    func summary(forArticleID id: UUID) async throws -> ArticleSummaryResult {
        switch stubbedResult {
        case .success(let value): return value
        case .failure(let error): throw error
        }
    }
}

// MARK: - Tests

@Suite(.tags(.intents))
@MainActor
struct SummarizeArticleIntentTests {


    // MARK: - Static helper: success path

    @Test func runReturnsSummarizerResult() async throws {
        let expected = ArticleSummaryResult(tldr: "A quick summary.", takeaways: ["Point A", "Point B"])
        let stub = StubSummarizer(result: expected)
        let articleID = UUID()

        let result = try await SummarizeArticleIntent.run(articleID: articleID, summarizer: stub)

        #expect(result == expected)
    }

    // MARK: - Static helper: not-found propagation

    @Test func runPropagatesArticleNotFoundError() async {
        let stub = StubSummarizer(throwing: SummarizeIntentError.articleNotFound)
        let articleID = UUID()

        do {
            _ = try await SummarizeArticleIntent.run(articleID: articleID, summarizer: stub)
            Issue.record("Expected SummarizeIntentError.articleNotFound to be thrown")
        } catch SummarizeIntentError.articleNotFound {
            // pass
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    // MARK: - Static helper: arbitrary error propagation

    @Test func runPropagatesArbitraryServiceError() async {
        struct ServiceError: Error {}
        let stub = StubSummarizer(throwing: ServiceError())
        let articleID = UUID()

        do {
            _ = try await SummarizeArticleIntent.run(articleID: articleID, summarizer: stub)
            Issue.record("Expected ServiceError to be thrown")
        } catch is ServiceError {
            // pass
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    // MARK: - Adapter cache-hit path (in-memory SwiftData)

    /// Seeds an `Article` with pre-populated `aiSummaryShort` AND intentionally
    /// empty `fullContent` + no `contentEncoded`. If the cache guard were absent
    /// or checked only for nil (not empty-string), the adapter would fall through
    /// to extraction and throw `noContentYet` — success here proves the cache
    /// path short-circuits before any service call.
    ///
    /// Because `CurrentContainerArticleSummarizer` reads
    /// `ModelContainerFactory.current` at call time, this test temporarily
    /// replaces `current` with an in-memory container, runs the adapter, then
    /// restores the original container in teardown.
    @Test func adapterReturnsCachedSummaryWithoutCallingService() async throws {
        // Build in-memory container
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        // Seed an article with a pre-cached summary but deliberately no
        // fullContent/contentEncoded — if the service were called it would
        // throw noContent, so a clean return proves the cache path fires.
        let feedURL = try #require(URL(string: "https://example.com/feed"))
        let feed = RSSFeed(title: "Test Feed", url: feedURL)
        context.insert(feed)

        let articleURL = try #require(URL(string: "https://example.com/article/1"))
        let article = Article(
            guid: UUID().uuidString,
            title: "Cached Article",
            publishedAt: Date(),
            url: articleURL,
            feedID: feed.id
            // contentEncoded intentionally omitted — extraction would fail
        )
        article.aiSummaryShort = "Cached TL;DR."
        article.setKeyTakeaways(["Takeaway 1", "Takeaway 2"])
        article.aiSummaryGeneratedAt = Date()
        context.insert(article)
        try context.save()
        let articleID = article.id

        // Swap ModelContainerFactory.current to the in-memory container,
        // restore afterwards so later tests stay clean.
        let originalContainer = ModelContainerFactory.current
        ModelContainerFactory.setCurrent(container)
        defer {
            ModelContainerFactory.setCurrent(originalContainer)
            }

        let adapter = CurrentContainerArticleSummarizer()
        let result = try await adapter.summary(forArticleID: articleID)

        #expect(result.tldr == "Cached TL;DR.")
        #expect(result.takeaways == ["Takeaway 1", "Takeaway 2"])
    }

    // MARK: - Adapter: empty aiSummaryShort falls through to regeneration

    /// Verifies that an empty `aiSummaryShort` is not treated as a valid cache
    /// hit. Seeds an article with `aiSummaryShort = ""` and full-text
    /// `contentEncoded` so the regeneration path can succeed. The adapter
    /// must produce a non-empty TL;DR, proving it did not return the empty string.
    ///
    /// Uses a `summarizeOverride` stub so the test never touches FoundationModels.
    @Test func adapterRegeneratesWhenCachedSummaryIsEmptyString() async throws {
        let paragraph = String(repeating: "This is a full paragraph of article content that discusses the topic at length. ", count: 8)
        let contentEncoded = """
        <html><body>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        </body></html>
        """

        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let feedURL = try #require(URL(string: "https://example.com/feed"))
        let feed = RSSFeed(title: "Test Feed", url: feedURL)
        context.insert(feed)

        let articleURL = try #require(URL(string: "https://example.com/article/empty-cache"))
        let article = Article(
            guid: UUID().uuidString,
            title: "Article With Empty Cached Summary",
            publishedAt: Date(),
            url: articleURL,
            contentEncoded: contentEncoded,
            feedID: feed.id
        )
        // Simulate a previous empty write — must NOT be served as a cache hit.
        article.aiSummaryShort = ""
        context.insert(article)
        try context.save()
        let articleID = article.id

        let originalContainer = ModelContainerFactory.current
        ModelContainerFactory.setCurrent(container)
        defer {
            ModelContainerFactory.setCurrent(originalContainer)
            }

        // Stub summarizer: returns a fixed non-empty result instantly.
        // This prevents FoundationModels from being called, making the test
        // deterministic and fast regardless of simulator model availability.
        let adapter = CurrentContainerArticleSummarizer(
            summarizeOverride: { _ in ("Regenerated TL;DR.", ["Takeaway A"]) }
        )
        let result = try await adapter.summary(forArticleID: articleID)

        #expect(result.tldr.isEmpty == false)
    }

    // MARK: - Adapter: extraction failure maps to couldNotLoad

    /// Seeds an article with no `contentEncoded` and an invalid URL scheme so
    /// `ArticleFullTextService` cannot extract via any tier. Verifies the adapter
    /// throws EXACTLY `SummarizeIntentError.couldNotLoad` — not `.noContentYet`,
    /// not a raw service error. The network-failure branch in
    /// `ArticleFullTextService` maps to `RSSError.parsingFailed`, which the
    /// adapter's `catch` block must convert to `couldNotLoad`.
    @Test func adapterMapsExtractionFailureToCouldNotLoad() async throws {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let feedURL = try #require(URL(string: "https://example.com/feed"))
        let feed = RSSFeed(title: "Test Feed", url: feedURL)
        context.insert(feed)

        // Invalid scheme ensures network fetch fails deterministically (no DNS,
        // no socket open) even in offline CI environments.
        let articleURL = try #require(URL(string: "wave-invalid-scheme://unreachable/article"))
        let article = Article(
            guid: UUID().uuidString,
            title: "Article Without Any Extractable Content",
            publishedAt: Date(),
            url: articleURL,
            feedID: feed.id
            // contentEncoded intentionally nil — forces extraction attempt
        )
        // fullContent also nil — confirms no cached extraction
        #expect(article.fullContent == nil)
        context.insert(article)
        try context.save()
        let articleID = article.id

        let originalContainer = ModelContainerFactory.current
        ModelContainerFactory.setCurrent(container)
        defer {
            ModelContainerFactory.setCurrent(originalContainer)
            }

        let adapter = CurrentContainerArticleSummarizer()
        do {
            _ = try await adapter.summary(forArticleID: articleID)
            Issue.record("Expected SummarizeIntentError.couldNotLoad to be thrown")
        } catch SummarizeIntentError.couldNotLoad {
            // pass — extraction failure correctly mapped to localized error
        } catch {
            Issue.record("Expected exactly SummarizeIntentError.couldNotLoad, got: \(error)")
        }
    }

    // MARK: - Adapter: deadline fires before extraction completes

    /// Injects a `SlowHTMLFetcher` (60 s stall) via `_fullTextServiceFactory`
    /// so the extraction child is guaranteed to still be in-flight when the
    /// 0.2 s deadline fires. Verifies two things:
    ///
    /// - **Critical 1:** The cancelled extraction task never persists
    ///   `fullContent` — `checkCancellation` guards in `ArticleFullTextService`
    ///   abort before any `modelContext.save()`.
    /// - **Critical 2:** `_summary` throws exactly `couldNotLoad` — not a raw
    ///   `CancellationError` or any other non-localized error that would reach
    ///   Siri as an opaque message.
    ///
    /// Uses a 0.2 s deadline so the test completes in well under 1 s.
    @Test func deadlineWinsKeepsFullContentNil() async throws {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let feedURL = try #require(URL(string: "https://example.com/feed"))
        let feed = RSSFeed(title: "Test Feed", url: feedURL)
        context.insert(feed)

        // Article with no contentEncoded — forces the web-fetch path, which
        // the SlowHTMLFetcher will stall indefinitely until cancelled.
        let articleURL = try #require(URL(string: "https://example.com/article/slow"))
        let article = Article(
            guid: UUID().uuidString,
            title: "Slow Article",
            publishedAt: Date(),
            url: articleURL,
            feedID: feed.id
        )
        #expect(article.fullContent == nil)
        context.insert(article)
        try context.save()
        let articleID = article.id

        let originalContainer = ModelContainerFactory.current
        ModelContainerFactory.setCurrent(container)
        defer {
            ModelContainerFactory.setCurrent(originalContainer)
            }

        // Critical 1 — direct service test: verify that a cancelled
        // extractFullContent task does NOT persist fullContent.
        let slowFetcher = SlowHTMLFetcher(delay: .seconds(60))
        let fullTextService = ArticleFullTextService(modelContext: context, htmlFetcher: slowFetcher)
        let cancellationTask = Task { @MainActor in
            try await fullTextService.extractFullContent(for: article)
        }
        // Give the task a moment to reach the fetch await, then cancel it.
        try await Task.sleep(for: .milliseconds(50))
        cancellationTask.cancel()
        let taskResult = await cancellationTask.result
        switch taskResult {
        case .success:
            Issue.record("Cancelled extraction task should not succeed")
        case .failure(let error):
            #expect(error is CancellationError || error is RSSError)
        }

        var checkDescriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.id == articleID }
        )
        checkDescriptor.fetchLimit = 1
        let refetched = try context.fetch(checkDescriptor)
        let checkedArticle = try #require(refetched.first)
        #expect(checkedArticle.fullContent == nil)

        // Critical 2 — group-shape test: inject SlowHTMLFetcher via
        // _fullTextServiceFactory so the deadline child is guaranteed to win,
        // then verify _summary throws EXACTLY couldNotLoad (not a raw
        // CancellationError or any other non-localized error that would leak
        // to Siri as opaque English text).
        let adapter = CurrentContainerArticleSummarizer(
            fullTextServiceFactory: { ctx in
                ArticleFullTextService(modelContext: ctx, htmlFetcher: SlowHTMLFetcher(delay: .seconds(60)))
            }
        )
        do {
            _ = try await adapter._summary(forArticleID: articleID, deadline: .milliseconds(200))
            Issue.record("Expected SummarizeIntentError.couldNotLoad from deadline")
        } catch SummarizeIntentError.couldNotLoad {
            // pass — deadline correctly fired couldNotLoad
        } catch {
            Issue.record("Expected couldNotLoad from deadline, got: \(error)")
        }
    }

    // MARK: - Adapter: not-found path

    @Test func adapterThrowsArticleNotFoundForUnknownID() async throws {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])

        let originalContainer = ModelContainerFactory.current
        ModelContainerFactory.setCurrent(container)
        defer {
            ModelContainerFactory.setCurrent(originalContainer)
            }

        let adapter = CurrentContainerArticleSummarizer()
        do {
            _ = try await adapter.summary(forArticleID: UUID())
            Issue.record("Expected SummarizeIntentError.articleNotFound")
        } catch SummarizeIntentError.articleNotFound {
            // pass
        } catch {
            Issue.record("Unexpected error: \(error)")
        }
    }

    // MARK: - Adapter: extraction path (never-opened article)

    /// Seeds an `Article` WITHOUT `fullContent` but WITH `contentEncoded` that
    /// satisfies `FeedFulltextAnalyzer.looksFull` (≥ 1500 plain-text chars,
    /// ≥ 4 `<p>` tags, no truncation markers).
    ///
    /// `ArticleFullTextService` takes the fast path (no network), sets
    /// `article.fullContent`, then a stub summarizer returns a fixed result
    /// instantly — no FoundationModels required.
    ///
    /// This is the primary Siri use-case: summarising an article the user has
    /// never tapped in the Reader.
    @Test func adapterExtractsContentAndSummarizesUnopenedArticle() async throws {
        // Build a synthetic full-text body that satisfies looksFull:
        // - stripped plain-text ≥ 1500 chars
        // - ≥ 4 <p> tags
        // - no truncation markers or trailing ellipsis
        let paragraph = String(repeating: "This is a full paragraph of article content that discusses the topic at length. ", count: 8)
        let contentEncoded = """
        <html><body>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        <p>\(paragraph)</p>
        </body></html>
        """

        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = container.mainContext

        let feedURL = try #require(URL(string: "https://example.com/feed"))
        let feed = RSSFeed(title: "Test Feed", url: feedURL)
        context.insert(feed)

        let articleURL = try #require(URL(string: "https://example.com/article/unopened"))
        let article = Article(
            guid: UUID().uuidString,
            title: "Unopened Article With Rich Content",
            publishedAt: Date(),
            url: articleURL,
            contentEncoded: contentEncoded,
            feedID: feed.id
        )
        // fullContent intentionally nil — this is the never-opened case
        #expect(article.fullContent == nil)
        context.insert(article)
        try context.save()
        let articleID = article.id

        let originalContainer = ModelContainerFactory.current
        ModelContainerFactory.setCurrent(container)
        defer {
            ModelContainerFactory.setCurrent(originalContainer)
            }

        // Stub summarizer: returns fixed values instantly so the test never
        // touches FoundationModels. Tier-1 extraction (contentEncoded fast path)
        // still runs — this seam only replaces the LLM/NLP step.
        let adapter = CurrentContainerArticleSummarizer(
            summarizeOverride: { _ in ("Stub TL;DR for unopened article.", ["Stub takeaway 1", "Stub takeaway 2"]) }
        )
        // Must complete without throwing — tier-1 extraction is local/instant,
        // well within any sane deadline.
        let result = try await adapter.summary(forArticleID: articleID)

        #expect(result.tldr.isEmpty == false)
        #expect(result.takeaways.isEmpty == false)
    }

    // MARK: - Localized error messages

    /// Verifies that `SummarizeIntentError.noContentYet` carries a speakable,
    /// user-facing message and does NOT contain any raw service error text.
    ///
    /// The app name "Wave" is part of the copy in every localization, so it
    /// works as a language-independent marker that the user-facing string —
    /// not a service-level fallback — came back.
    @Test func noContentYetErrorIsLocalized() {
        let error = SummarizeIntentError.noContentYet
        // CustomLocalizedStringResourceConvertible — read the resource key
        let resource = error.localizedStringResource
        let description = String(localized: resource)
        #expect(description.contains("Wave"))
        #expect(description.contains("No article content") == false)
    }

    /// Verifies that `SummarizeIntentError.couldNotLoad` is user-facing copy —
    /// not a raw Swift/service error string.
    @Test func couldNotLoadErrorIsLocalized() {
        let error = SummarizeIntentError.couldNotLoad
        let resource = error.localizedStringResource
        let description = String(localized: resource)
        #expect(description.contains("Wave"))
        #expect(description.lowercased().contains("error") == false)
    }
}
