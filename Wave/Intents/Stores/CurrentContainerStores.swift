import Foundation
import SwiftData
import os

/// A re-resolving adapter that creates a fresh `SwiftDataArticleStore` on
/// every call by reading `ModelContainerFactory.current` at call time.
///
/// This avoids the container-staleness bug: if we captured the container
/// once at registration time and the user later activates iCloud sync,
/// `AppContainerRuntime.reloadForCurrentPolicy()` would rebuild the
/// container but the registered store would keep writing through the old
/// one. Per-call resolution means intents always hit the container the
/// app is currently using — same pattern as `BackfillExecutor`.
///
/// One instance of this type is registered for both `ArticleStore` and
/// `FeedStore` dependencies; both conformances live in extensions below
/// (same workaround as `SwiftDataArticleStore` — attaching nonisolated
/// protocols to the primary declaration breaks isolation inference under
/// MainActor-default isolation).
nonisolated final class CurrentContainerArticleStore: Sendable {

    nonisolated deinit { }

    // MARK: - Private helpers

    /// Reads the factory on the MainActor, then wraps the result in a
    /// `@ModelActor`-backed store. Creating a `@ModelActor` is cheap —
    /// it allocates a private `ModelContext` and an executor, nothing more.
    private func makeStore() async -> SwiftDataArticleStore {
        let container = await MainActor.run { ModelContainerFactory.current }
        return SwiftDataArticleStore(modelContainer: container)
    }
}

// MARK: - ArticleStore

extension CurrentContainerArticleStore: ArticleStore {
    func unreadArticles(limit: Int) async throws -> [ArticleSnapshot] {
        try await makeStore().unreadArticles(limit: limit)
    }

    func article(id: UUID) async throws -> ArticleSnapshot? {
        try await makeStore().article(id: id)
    }

    func articles(ids: [UUID]) async throws -> [ArticleSnapshot] {
        try await makeStore().articles(ids: ids)
    }

    func searchArticles(matching text: String, limit: Int) async throws -> [ArticleSnapshot] {
        try await makeStore().searchArticles(matching: text, limit: limit)
    }

    func savedArticles(limit: Int) async throws -> [ArticleSnapshot] {
        try await makeStore().savedArticles(limit: limit)
    }

    func setRead(_ isRead: Bool, id: UUID) async throws {
        try await makeStore().setRead(isRead, id: id)
    }

    func setReadLater(_ isReadLater: Bool, id: UUID) async throws {
        try await makeStore().setReadLater(isReadLater, id: id)
    }
}

// MARK: - FeedStore

extension CurrentContainerArticleStore: FeedStore {
    func allFeeds() async throws -> [FeedSnapshot] {
        try await makeStore().allFeeds()
    }

    func feeds(ids: [UUID]) async throws -> [FeedSnapshot] {
        try await makeStore().feeds(ids: ids)
    }

    func addFeed(url: URL) async throws -> FeedSnapshot {
        try await makeStore().addFeed(url: url)
    }
}

// MARK: - CurrentContainerArticleSummarizer

/// Production `ArticleSummarizing` adapter for `SummarizeArticleIntent`.
///
/// Resolves `ModelContainerFactory.current` at call time (same staleness-
/// avoidance rationale as `CurrentContainerArticleStore`), fetches the
/// `Article` on the MainActor via the container's `mainContext`, and either:
///
/// - **Cache-hit path:** returns the previously cached `aiSummaryShort` /
///   `aiKeyTakeaways` immediately — no model invocation, fast Siri path.
/// - **Cache-miss path:** calls the EXISTING `ArticleSummaryService` on the
///   MainActor and writes back `aiSummaryShort`, `setKeyTakeaways`, and
///   `aiSummaryGeneratedAt`, then saves — mirroring
///   `ReaderView+Actions.generateSummaryIfNeeded` exactly.
///
/// The `Article` `@Model` object never leaves the MainActor closure; only the
/// plain `ArticleSummaryResult` value type crosses the boundary.
///
/// **Isolation note:** `nonisolated` on the type declaration is safe here
/// because this class has no mutable stored properties — unlike
/// `CurrentContainerArticleStore` it carries no state at all. The
/// `@Dependency` stored property that the intent holds is on the *intent*
/// type, not here.
///
/// **Test seams (DEBUG only):** the two optional closure overrides let unit
/// tests inject deterministic stubs without touching `AppDependencyManager`
/// or FoundationModels. Production code uses the default `init()` which
/// leaves both nil — no behavioral change.
nonisolated final class CurrentContainerArticleSummarizer: Sendable {

    nonisolated deinit { }

#if DEBUG
    /// Overrides the `ArticleFullTextService` factory used inside
    /// `_summary(forArticleID:deadline:)`. When non-nil, the closure is called
    /// with the current `ModelContext` instead of `ArticleFullTextService(modelContext:)`.
    /// Used by the deadline test to inject `SlowHTMLFetcher` without network access.
    nonisolated(unsafe) var _fullTextServiceFactory: (@MainActor (ModelContext) -> ArticleFullTextService)?

    /// Overrides the summarise step in `_summary(forArticleID:deadline:)`.
    /// When non-nil, `ArticleSummaryService.generateSummary` is replaced with
    /// this closure — no FoundationModels, no network required in tests.
    nonisolated(unsafe) var _summarizeOverride: (@MainActor (Article) async throws -> (short: String, takeaways: [String]))?

    init(
        fullTextServiceFactory: (@MainActor (ModelContext) -> ArticleFullTextService)? = nil,
        summarizeOverride: (@MainActor (Article) async throws -> (short: String, takeaways: [String]))? = nil
    ) {
        self._fullTextServiceFactory = fullTextServiceFactory
        self._summarizeOverride = summarizeOverride
    }
#endif
}

extension CurrentContainerArticleSummarizer: ArticleSummarizing {

    /// Protocol witness — forwards to the internal implementation with the
    /// production 8 s deadline. Tests call `_summary(forArticleID:deadline:)`
    /// directly with a shorter deadline.
    func summary(forArticleID id: UUID) async throws -> ArticleSummaryResult {
        try await _summary(forArticleID: id, deadline: .seconds(8))
    }
}

extension CurrentContainerArticleSummarizer {

    /// Full implementation of the summarisation flow.
    ///
    /// Both `ModelContainerFactory.current` and `ArticleSummaryService` are
    /// `@MainActor`; keeping the whole call sequence on that actor avoids
    /// sending the `@Model` object across actor boundaries (which is
    /// prohibited in strict concurrency).
    ///
    /// **Timeout shape:** Siri's intent execution budget is ~10 s. We race
    /// the extraction step (the only network-bound work) against `deadline`
    /// (production default 8 s). If extraction times out, `couldNotLoad` is
    /// thrown before reaching the LLM summarisation step. Summarisation
    /// itself is fast (~1–2 s on-device) and runs only after extraction
    /// succeeds, so it is not raced separately.
    ///
    /// **Group shape:** `withThrowingTaskGroup` with two children — the
    /// extraction child and the sleep/deadline child. A `defer { group.cancelAll() }`
    /// ensures both children are always cancelled when the group body exits.
    /// After consuming the first result (winner), the loser is drained with
    /// `try? await group.next()` so its `CancellationError` never escapes raw
    /// to Siri. Outcomes:
    /// - **Fast success** (extraction finishes first): deadline child cancelled
    ///   via `cancelAll()`; loser drained silently; function proceeds to LLM.
    /// - **Deadline fires first**: extraction child cancelled; the
    ///   `Task.checkCancellation()` guards in `ArticleFullTextService` make it
    ///   throw `CancellationError` instead of persisting partial mutations,
    ///   so the article is not left in a half-written state; `couldNotLoad`
    ///   is re-thrown to Siri.
    /// - **Extraction fails before deadline**: error mapped to `couldNotLoad`;
    ///   deadline child cancelled and drained.
    ///
    /// The `deadline` parameter is `internal` so tests can pass a short value
    /// (e.g. 0.2 s) without exposing tuneability through the public protocol.
    @MainActor
    func _summary(forArticleID id: UUID,
                  deadline: Duration) async throws -> ArticleSummaryResult {
        let container = ModelContainerFactory.current
        // Shared-context caveat: this is the UI's mainContext. If the
        // extraction deadline fires, the service's rollback() discards ALL
        // pending unsaved changes on it — acceptable because the app saves
        // eagerly after mutations, so the exposure window is tiny.
        let context = container.mainContext

        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.id == id }
        )
        descriptor.fetchLimit = 1
        let articles = try context.fetch(descriptor)

        guard let article = articles.first else {
            throw SummarizeIntentError.articleNotFound
        }

        // Cache-hit path — return stored values without touching the model.
        // Empty string must fall through so Siri never speaks an empty dialog.
        if let cached = article.aiSummaryShort, !cached.isEmpty {
            let takeaways = article.keyTakeaways ?? []
            return ArticleSummaryResult(tldr: cached, takeaways: takeaways)
        }

        // Cache-miss path — mirrors ReaderView+Actions.generateSummaryIfNeeded.
        // NOTE: keep this extract/persist sequence in sync with that path when
        // changing extraction or write-back logic.
        //
        // 1. If fullContent is absent, run the extraction pipeline first so
        //    Siri can summarise articles the user has never opened (the common
        //    case). Tier-1 extraction (contentEncoded fast path) is local and
        //    has no network dependency for most feeds.
        if article.fullContent == nil || article.fullContent?.isEmpty == true {
            // Race extraction against the deadline. Under Swift 6, `addTask`
            // takes a `sending` closure — capturing the `@Model` `article` (or
            // a service that holds it) while the parent still uses `article`
            // is illegal. Re-fetch by Sendable `articleID` inside a typed
            // `@MainActor` operation (explicit type so the closure is
            // sendable; bare `{ @MainActor in … }` is not inferred that way).
            let articleID = article.id
#if DEBUG
            let fullTextFactory = _fullTextServiceFactory
#else
            let fullTextFactory: (@MainActor (ModelContext) -> ArticleFullTextService)? = nil
#endif
            let extractOperation: @MainActor () async throws -> Void = {
                try await Self.extractFullContentForSummary(
                    articleID: articleID,
                    factory: fullTextFactory
                )
            }

            try await withThrowingTaskGroup(of: Void.self) { group in
                // Always cancel the loser when the group body exits — this
                // covers both the success path and any thrown-error path.
                defer { group.cancelAll() }

                group.addTask(operation: extractOperation)
                group.addTask {
                    // Deadline child — fires `couldNotLoad` after `deadline`.
                    try await Task.sleep(for: deadline)
                    throw SummarizeIntentError.couldNotLoad
                }

                // Consume the winner.  Capture the error so we can cancel the
                // loser before draining it — without the explicit cancelAll()
                // here, the drain would block for the loser's full duration
                // (e.g. 60 s SlowHTMLFetcher in tests, or a real network fetch
                // in production).  The defer is a safety net but fires only
                // when the body exits, which is too late.
                var winnerError: Error?
                do {
                    // .next() returns nil only when the group is empty, which
                    // cannot happen here (we always add two children above).
                    try await group.next()
                } catch {
                    // Map any non-SummarizeIntentError to couldNotLoad so
                    // Siri always speaks a German, human-readable message.
                    if error is SummarizeIntentError {
                        winnerError = error
                    } else {
                        winnerError = SummarizeIntentError.couldNotLoad
                    }
                }

                // Cancel the loser NOW so the drain below resolves as a
                // fast CancellationError rather than waiting for completion.
                group.cancelAll()
                // Drain the cancelled loser — swallow its CancellationError.
                try? await group.next()

                if let error = winnerError {
                    throw error
                }
            }
        }

        // 2. Call the summary service. Map service-level errors to localized,
        //    speakable intent errors so Siri never speaks raw English text.
        //    In DEBUG builds a test-injected override can replace the real
        //    ArticleSummaryService to avoid FoundationModels/network.
        //
        // Extraction child re-fetched by ID on the same `mainContext`;
        // `article` here is that identity-mapped instance (updated
        // `fullContent`). If this path ever uses a private context, refresh
        // `fullContent` before summarizing instead of relying on identity.
        let result: (short: String, takeaways: [String])
        do {
#if DEBUG
            if let override = _summarizeOverride {
                result = try await override(article)
            } else {
                let service = ArticleSummaryService()
                result = try await service.generateSummary(for: article)
            }
#else
            let service = ArticleSummaryService()
            result = try await service.generateSummary(for: article)
#endif
        } catch ArticleSummaryService.SummaryError.noContent {
            throw SummarizeIntentError.noContentYet
        } catch let intentError as SummarizeIntentError {
            throw intentError
        } catch {
            throw SummarizeIntentError.couldNotLoad
        }

        // 3. Write-back — guard against the article being deleted while we
        //    were summarising (SwiftData sets isDeleted = true on pending deletes).
        guard !article.isDeleted else {
            throw SummarizeIntentError.articleNotFound
        }
        article.aiSummaryShort = result.short
        article.setKeyTakeaways(result.takeaways)
        article.aiSummaryGeneratedAt = Date()
        do {
            try context.save()
        } catch {
            throw SummarizeIntentError.couldNotLoad
        }

        return ArticleSummaryResult(tldr: result.short, takeaways: result.takeaways)
    }

    /// Re-fetches the article on the MainActor and runs full-text extraction.
    /// Used from the TaskGroup child so only `articleID` (Sendable) crosses
    /// the `addTask` boundary under Swift 6 region isolation.
    @MainActor
    private static func extractFullContentForSummary(
        articleID: UUID,
        factory: (@MainActor (ModelContext) -> ArticleFullTextService)?
    ) async throws {
        let context = ModelContainerFactory.current.mainContext
        var descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.id == articleID }
        )
        descriptor.fetchLimit = 1
        guard let article = try context.fetch(descriptor).first else {
            throw SummarizeIntentError.articleNotFound
        }
        let fullTextService = factory?(context) ?? ArticleFullTextService(modelContext: context)
        try await fullTextService.extractFullContent(for: article)
    }
}
