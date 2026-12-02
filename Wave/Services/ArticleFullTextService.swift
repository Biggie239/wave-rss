import Foundation
import SwiftData
import os

/// Article-extraction orchestration extract from `FeedManager` —
/// Phase 4 of the audit's modularisation roadmap. Owns the
/// **fast-path / web-fetch / extract / persist** flow that drives
/// the Reader view's "Get full article" action and the post-refresh
/// background extraction triggered by `feed.autoExtractFullContent`.
///
/// Does **not** own the actual content-extraction algorithm — that's
/// `ArticleExtractor`, the 1500-line workhorse this service delegates
/// to. The split here is about pulling the *orchestration glue*
/// (fast-path heuristic, fetch routing, image dedup, error
/// persistence) out of FeedManager so each concern has a clear home.
///
/// `FeedManager.extractFullContent(for:)` continues to be the public
/// API surface — it forwards through here so existing call sites
/// (ReaderView, the post-refresh extraction Task) don't need to
/// change.
@MainActor
final class ArticleFullTextService {

    // MARK: - Dependencies

    private let modelContext: ModelContext
    private let htmlFetcher: any HTMLFetching
    private let fullTextAnalyzer: FeedFulltextAnalyzer

    init(
        modelContext: ModelContext,
        htmlFetcher: any HTMLFetching = HTMLFetcher(),
        fullTextAnalyzer: FeedFulltextAnalyzer = FeedFulltextAnalyzer()
    ) {
        self.modelContext = modelContext
        self.htmlFetcher = htmlFetcher
        self.fullTextAnalyzer = fullTextAnalyzer
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional.
    nonisolated deinit { }

    // MARK: - Public API

    /// Resolves the article's full body via one of two paths:
    /// 1. **Fast path** — when `article.contentEncoded` already looks
    ///    full (per `FeedFulltextAnalyzer`), parse it directly with
    ///    `ArticleExtractor.extractOffMain`. No web fetch, no
    ///    battery cost. og:image upgrade isn't possible on this path
    ///    because contentEncoded doesn't carry page-level meta tags.
    /// 2. **Web-fetch path** — pull the article URL via `HTMLFetcher`
    ///    (Mobile-Safari UA, tracking-param strip, charset-aware
    ///    decoding, 15s timeout), then extract. og:image / twitter:image
    ///    upgrade is allowed on this path.
    ///
    /// Persists `fullContent`, `estimatedReadingMinutes`,
    /// `extractionError` + `extractionRecoveryInfo`, paywall status,
    /// hero `imageURL` upgrade, and structured content blocks (with
    /// duplicate-hero-image dedup applied).
    ///
    /// Throws `RSSError.parsingFailed` only when the HTTP fetch
    /// itself fails. Extraction errors surfaced through
    /// `result.error` are persisted on the article, not thrown.
    func extractFullContent(for article: Article) async throws {
        let signpostID = PerformanceSignpost.signposter.makeSignpostID()
        let signpostState = PerformanceSignpost.signposter.beginInterval("ArticleExtract", id: signpostID)
        defer { PerformanceSignpost.signposter.endInterval("ArticleExtract", signpostState) }

        let html: String
        let canUpgradeImage: Bool

        // Fast path
        if let contentEncoded = article.contentEncoded,
           fullTextAnalyzer.looksFull(contentEncoded) {
            Logger.feed.info("Skipping web fetch for \(article.url.absoluteString) — feed contentEncoded looks full")
            html = contentEncoded
            canUpgradeImage = false
        } else {
            // Web-fetch path
            do {
                let fetched = try await htmlFetcher.fetch(article.url, timeout: HTMLFetcher.defaultTimeout)
                // If the task was cancelled while the network call was in
                // flight (e.g. the 8 s intent deadline fired), bail before
                // touching the model context. No mutations have occurred yet
                // on this path, so no rollback is needed.
                try Task.checkCancellation()
                html = fetched.html
                canUpgradeImage = true
            } catch is CancellationError {
                // Re-throw cancellation without persisting anything — the
                // intent deadline already threw couldNotLoad; writing here
                // would mutate the context after the intent returned an error.
                throw CancellationError()
            } catch {
                // Persist the network-failure error only when the task is
                // still live; skip both the write and the re-throw on
                // cancellation so the already-returned intent error wins.
                try Task.checkCancellation()
                article.extractionError = .networkFailure
                article.extractionRecoveryInfo = ExtractionError.networkFailure.recoverySuggestion
                // Guard the save against a race between the catch and here.
                try Task.checkCancellation()
                try modelContext.save()
                throw RSSError.parsingFailed
            }
        }

        let shouldUpgradeHero = canUpgradeImage
            && (article.imageURL == nil || Self.shouldUpgradeImage(article.imageURL))
        let payload = try await ArticleExtractor.extractOffMain(
            .init(
                html: html,
                sourceURL: article.url,
                feedContentEncoded: article.contentEncoded,
                feedSummary: article.summary,
                articleTitle: article.title,
                extractHighResImage: shouldUpgradeHero
            )
        )
        let result = payload.result

        article.fullContent = result.content.isEmpty ? nil : result.content
        article.estimatedReadingMinutes = payload.readingMinutes
        article.extractionError = result.error
        article.extractionRecoveryInfo = result.error.recoverySuggestion
        // Persist the granular paywall classification so ReaderView
        // can show the soft-paywall banner ahead of the body. (Hard
        // paywall already triggers .previewOnly via
        // ExtractionError.paywall.)
        article.paywallStatusKind = result.paywallStatus.storageKind
        article.paywallReasonRaw = result.paywallStatus.reason?.rawValue

        // Hero-image upgrade — try high-res before deduplicating it
        // out of the structured content blocks below. Only valid on
        // the web-fetch path (contentEncoded doesn't carry meta tags).
        if shouldUpgradeHero, let highResImage = payload.highResImage {
            article.imageURL = highResImage
        }

        // Persist structured blocks from the same chosen extraction
        // source as `fullContent`. Drop a leading hero-image block
        // when it duplicates the article's already-shown imageURL.
        let filteredBlocks = Self.deduplicateHeroImage(
            in: result.contentBlocks,
            heroImageURL: article.imageURL
        )
        if !filteredBlocks.isEmpty {
            article.setContentBlocks(filteredBlocks)
        } else {
            article.structuredContent = nil
        }

        // Guard the final persist: if the deadline cancelled us after the
        // field mutations above but before save, rollback the pending
        // in-memory changes and propagate CancellationError so the caller
        // (intent group) sees a clean abort rather than a half-written article.
        do {
            try Task.checkCancellation()
        } catch {
            modelContext.rollback()
            throw error
        }
        try modelContext.save()
    }

    /// Best-effort variant used by the post-refresh background
    /// extraction TaskGroup. Looks up the article by
    /// `PersistentIdentifier`, swallows errors so one stuck
    /// extraction can't poison the batch.
    func extractFullContentIfAvailable(for articleID: PersistentIdentifier) async {
        guard let article = modelContext.model(for: articleID) as? Article else {
            return
        }
        try? await extractFullContent(for: article)
    }

    // MARK: - Pure helpers (testable)

    /// Whether `url` looks like a thumbnail or low-resolution image
    /// that should be replaced when a higher-res candidate (page-
    /// level og:image / twitter:image) is available. Pure heuristic —
    /// nonisolated static so it's testable without a model context.
    nonisolated static func shouldUpgradeImage(_ url: URL?) -> Bool {
        guard let url else { return true }
        let urlString = url.absoluteString.lowercased()
        let lowResIndicators = ["thumb", "thumbnail", "small", "150x", "200x", "preview"]
        return lowResIndicators.contains { urlString.contains($0) }
    }

    /// Drops a leading `.image` block whose URL matches the article's
    /// hero image. Forwards to `FeedImageDeduplicationPolicy` —
    /// service-side wrapper kept for symmetry with the legacy
    /// FeedManager helper signature.
    nonisolated static func deduplicateHeroImage(
        in blocks: [ContentBlock],
        heroImageURL: URL?
    ) -> [ContentBlock] {
        FeedImageDeduplicationPolicy.removingDuplicateHeroImage(
            from: blocks,
            heroImageURL: heroImageURL
        )
    }
}
