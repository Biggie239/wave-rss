import SwiftUI
import SwiftData
import OSLog

/// Content-lifecycle methods lifted out of `ReaderView` per the
/// audit's "ReaderView weiter zerlegen" recommendation. Owns:
/// - Full-content extraction (`extractFullContent`)
/// - High-res image upgrade (`upgradeToHighResImageIfNeeded`)
/// - Renderable-block resolution + auto-reveal
/// - Diagnostics snapshot wiring for the Reader's content-mode
///   policy
///
/// Same-module extension: `@State` / `@AppStorage` properties of
/// the parent `ReaderView` are reachable here.
extension ReaderView {

    /// Ends the in-flight `ReaderOpen` signpost exactly once.
    func endReaderOpenIfNeeded() {
        guard let state = readerOpenSignpostState else { return }
        PerformanceSignpost.signposter.endInterval("ReaderOpen", state)
        readerOpenSignpostState = nil
    }

    // MARK: - Full-content extraction

    /// Trigger the full-text extraction pipeline for the current
    /// article. Updates `contentBlocks` + `showFullContent` on
    /// success; relies on `FeedManager` to set
    /// `article.extractionError` on failure (the view's
    /// `extractActionView` then shows `ExtractionErrorView`).
    func extractFullContent() async {
        guard let feedManager else { return }

        isExtractingContent = true

        do {
            try await feedManager.extractFullContent(for: article)

            // Only show full content if extraction actually succeeded.
            // Always go through prepareAndReveal so large bodies defer the
            // structured parse off the main actor (same path as open).
            if article.extractionError == nil || article.extractionError == ExtractionError.none {
                if let fullContent = article.fullContent, !fullContent.isEmpty {
                    prepareAndRevealFullContent(fullContent, forceReveal: true)
                } else {
                    contentBlocks = []
                }
            }
            // If there's an extraction error, the view will show
            // ExtractionErrorView via the existing else-if branch.
        } catch {
            // Network/parsing error — extractionError is already set
            // by FeedManager.
        }

        isExtractingContent = false
        endReaderOpenIfNeeded()
    }

    // MARK: - High-res image upgrade

    /// Best-effort upgrade of `article.imageURL` from a low-res
    /// thumbnail to whatever the page's `og:image` /
    /// `twitter:image` / largest-srcset offers. Silently fails on
    /// any error — the existing image stays as-is.
    ///
    /// `shouldUpgradeImage` heuristic forwarded to
    /// `ArticleFullTextService.shouldUpgradeImage` (Phase 4 of the
    /// FeedManager modularisation) so the rule lives in one place.
    func upgradeToHighResImageIfNeeded() async {
        guard ArticleFullTextService.shouldUpgradeImage(article.imageURL) else { return }

        do {
            let (data, _) = try await URLSession.shared.data(from: article.url)
            guard let html = String(data: data, encoding: .utf8) else { return }

            if let highResURL = ArticleImageDiscovery.extractHighResImage(from: html) {
                await MainActor.run {
                    article.imageURL = highResURL
                    modelContext.save(.background, "reader content")
                }
            }
        } catch {
            // Silently fail — best-effort enhancement.
        }
    }

    // MARK: - Renderable-block resolution

    /// Picks the source for the `[ContentBlock]` array the body
    /// renders: stored structured blocks if present (preferred —
    /// these survive across launches), otherwise re-extract from
    /// the supplied `fallbackContent` HTML.
    func preferredRenderableBlocks(from article: Article, fallbackContent: String) -> [ContentBlock] {
        if let storedBlocks = article.contentBlocks, !storedBlocks.isEmpty {
            return storedBlocks
        }
        let extractor = ArticleExtractor()
        return extractor.extractStructuredContent(from: fallbackContent)
    }

    // MARK: - Content-mode + auto-reveal

    /// Forwards to `diagnosticsSnapshot(...).mode` so the body's
    /// content-branch decision uses the same policy that the
    /// debug-only diagnostics logger reports on.
    func contentMode(
        for article: Article,
        fallbackContent: String,
        blocks: [ContentBlock]
    ) -> ReaderContentMode {
        diagnosticsSnapshot(for: article, fallbackContent: fallbackContent, blocks: blocks).mode
    }

    /// Loads structured blocks (sync for small / stored JSON; deferred for
    /// large blobs) and reveals full content. Large sync
    /// `extractStructuredContent` on ~100 KB seed HTML was freezing Reader
    /// open on the main actor. Pass `forceReveal: true` from extraction
    /// success so a user who previously hid the body still sees the new
    /// extract (auto-reveal alone is gated).
    func prepareAndRevealFullContent(_ fullContent: String, forceReveal: Bool = false) {
        let strategy = ReaderFullContentPreparation.strategy(
            hasStoredBlocks: !(article.contentBlocks?.isEmpty ?? true),
            fullContent: fullContent
        )

        switch strategy {
        case .useStoredBlocks:
            contentBlocks = article.contentBlocks ?? []
            revealFullContent(force: forceReveal, fullContent: fullContent)

        case .deferredStructuredParse:
            // Plain-text first; structured parse off the main actor.
            revealFullContent(force: forceReveal, fullContent: fullContent)
            let articleID = article.id
            deferredStructuredParseTask?.cancel()
            deferredStructuredParseTask = ReaderDeferredStructuredParse.schedule(
                html: fullContent,
                expectedArticleID: articleID,
                currentArticleID: { article.id },
                flight: structuredParseFlight,
                publish: { blocks in
                    contentBlocks = blocks
                }
            )

        case .syncStructuredParse:
            contentBlocks = preferredRenderableBlocks(from: article, fallbackContent: fullContent)
            revealFullContent(force: forceReveal, fullContent: fullContent)
        }
    }

    private func revealFullContent(force: Bool, fullContent: String) {
        if force {
            withAnimation(DesignTokens.Animation.spring) {
                showFullContent = true
            }
            hasAutoPresentedFullContent = true
        } else {
            autoRevealFullContentIfNeeded(fullContent: fullContent)
        }
    }

    /// Auto-reveal full-content when the article carries a stored
    /// `fullContent` blob and the user hasn't already toggled the
    /// reveal manually. Gated by
    /// `ReaderContentPresentationPolicy.shouldAutoRevealFullContent`.
    ///
    /// Does **not** force a sync structured re-parse for large blobs —
    /// callers that already prepared `contentBlocks` (or intentionally
    /// left them empty for plain-text-first) keep that choice.
    func autoRevealFullContentIfNeeded(fullContent: String?) {
        guard ReaderContentPresentationPolicy.shouldAutoRevealFullContent(
            showFullContent: showFullContent,
            hasAutoPresentedFullContent: hasAutoPresentedFullContent,
            fullContent: fullContent
        ) else {
            return
        }

        guard let fullContent else { return }
        if contentBlocks.isEmpty,
           !ReaderPlainTextChunker.shouldLazyRender(fullContent) {
            contentBlocks = preferredRenderableBlocks(from: article, fallbackContent: fullContent)
        }
        withAnimation(DesignTokens.Animation.spring) {
            showFullContent = true
        }
        hasAutoPresentedFullContent = true
    }

    // MARK: - Diagnostics snapshot

    /// Convenience — same shape as `diagnosticsSnapshot(...)` but
    /// pinned to the live ReaderView state. Used by the
    /// `logReaderDiagnostics` DEBUG path.
    var readerDiagnosticsSnapshot: ReaderDiagnosticsSnapshot {
        diagnosticsSnapshot(
            for: article,
            fallbackContent: article.fullContent,
            blocks: contentBlocks
        )
    }

    /// Builds the snapshot the content-mode dispatcher reads. Pure
    /// — no side effects on view state.
    func diagnosticsSnapshot(
        for article: Article,
        fallbackContent: String?,
        blocks: [ContentBlock]
    ) -> ReaderDiagnosticsSnapshot {
        let trimmedContent = fallbackContent?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let report = blocks.isEmpty
            ? nil
            : contentQualityValidator.evaluateStructuredContent(blocks: blocks, fullText: trimmedContent)
        let mode = ReaderContentPresentationPolicy.contentMode(
            hasFullContent: !trimmedContent.isEmpty,
            hasStructuredBlocks: !blocks.isEmpty,
            extractionError: article.extractionError,
            confidenceReport: report
        )

        return ReaderDiagnosticsSnapshot(
            mode: mode,
            confidenceReport: report,
            extractionError: article.extractionError,
            hasFullContent: !trimmedContent.isEmpty,
            hasStructuredBlocks: !blocks.isEmpty
        )
    }

    #if DEBUG
    func logReaderDiagnostics(_ snapshot: ReaderDiagnosticsSnapshot) {
        Logger.reader.debug("\(snapshot.logMessage, privacy: .public)")
    }
    #endif
}
