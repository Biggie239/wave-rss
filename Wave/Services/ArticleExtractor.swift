import Foundation
import UIKit
import SwiftSoup

nonisolated struct ArticleExtractor {
    /// Readability-based extractor for DOM-based scoring extraction
    private let readabilityExtractor = ReadabilityExtractor()
    private let contentQualityValidator = ContentQualityValidator()
    private let paywallDetector = PaywallDetector()
    /// HTML → `[ContentBlock]` walker (Phase 2 of the audit's
    /// recommended ArticleExtractor split). Owns the per-element
    /// switch + list-item / table assembly; ArticleExtractor keeps
    /// the strategy/orchestration glue and the public API surface.
    /// `ContentQualityValidator` is a stateless struct so a fresh
    /// instance for the converter matches the one above.
    private let blockConverter = ArticleBlockConverter()
    /// Post-extraction validation + cleanup (Phase 3 of the split).
    /// Owns error classification, paywall-text clamping, leading-
    /// title-heading dedup, embedded-chrome trimming, and
    /// drop-block heuristics. `ContentQualityValidator` and
    /// `PaywallDetector` are stateless so fresh instances match
    /// the ones above.
    private let extractionValidator = ArticleExtractionValidator()

    nonisolated struct ArticleExtractionResult: Sendable {
        let content: String
        let contentHTML: String?
        let contentBlocks: [ContentBlock]
        let confidenceReport: ExtractionConfidenceReport?
        let error: ExtractionError
        /// Granular paywall classification produced by PaywallDetector.
        /// Defaults to `.free` so callers that don't pass paywall context
        /// still see the same shape they did pre-Phase-2.
        let paywallStatus: PaywallStatus
    }

    // MARK: - Shared Selectors / Tokens

    /// CSS selectors for the primary content container, ordered by specificity
    private static let primaryContainerSelectors: [String] = [
        "article",
        "main",
        "[role=main]",
        ".content",
        ".post-content",
        ".article-body",
        ".entry-content",
        "#content",
        ".post",
        ".entry"
    ]

    /// CSS selectors for the fallback content container (more lenient)
    private static let fallbackContainerSelectors: [String] = [
        "article",
        "main",
        "[role=main]",
        ".post-content",
        ".article-body",
        ".entry-content",
        "#content"
    ]

    /// HTML tag names that should be removed entirely (semantic non-content).
    /// `internal` because `ArticleBlockConverter` (Phase 2 of the
    /// extractor split) needs the same selector for its
    /// `extractStructuredContentFragment` cleanup step.
    static let removeTagSelector =
        "nav, header, footer, aside, form, button, noscript, script, style"

    /// Class tokens that mark unwanted elements. Class attribute values are split on
    /// whitespace, hyphens, and underscores before matching, so a class like
    /// "social-share-list" tokenizes to ["social","share","list"] and matches "share".
    /// Note: "header"/"footer" are intentionally NOT here — the `<header>` and `<footer>`
    /// TAGS are removed via removeTagSelector, and as class tokens they appear inside
    /// legitimate content containers like "article-content-header".
    private static let removeClassTokens: Set<String> = [
        "sidebar", "menu", "nav", "ad", "ads", "advertisement",
        "social", "share", "sharing", "related", "recommended", "suggestions",
        "toolbar", "byline", "bio", "contributor",
        "newsletter", "signup", "subscribe", "cta",
        "promo", "alert", "banner", "popup", "modal", "comment", "comments",
        "breadcrumb", "dateline", "trending", "popular",
        "disclaimer", "badge", "visitor"
    ]

    /// Split an attribute value into tokens for whole-token matching against
    /// `removeClassTokens`. Splits on whitespace, hyphens, and underscores.
    private static let tokenSeparators = CharacterSet(charactersIn: " -_")

    /// Split an attribute value into lower-cased tokens by
    /// whitespace, hyphens, and underscores. `internal` because
    /// `ArticleBlockConverter` (Phase 2) needs the same tokenization
    /// for its `shouldKeepList` / table chrome detection.
    static func tokenize(_ value: String) -> Set<String> {
        Set(value.lowercased()
            .components(separatedBy: tokenSeparators)
            .filter { !$0.isEmpty })
    }

    // MARK: - Top-Level Pipeline

    /// Extract content with fallback strategies and error detection
    func extractContentWithFallback(from html: String) -> (content: String, error: ExtractionError) {
        let result = extractBestResult(from: html)
        return (result.content, result.error)
    }

    func extractBestResult(
        from html: String,
        sourceURL: URL? = nil,
        feedContentEncoded: String? = nil,
        feedSummary: String? = nil,
        articleTitle: String? = nil
    ) -> ArticleExtractionResult {
        let readabilityResult = readabilityExtractor.extract(from: html)
        let primaryCandidate = extractPrimaryCandidate(from: html)
        let fallbackCandidate = extractFallbackCandidate(from: html)
        let paragraphContent = extractParagraphs(from: html)

        if readabilityResult.textContent.count > 200 {
            return finalizeExtraction(
                textContent: readabilityResult.textContent,
                contentHTML: readabilityResult.content,
                blocks: readabilityResult.contentBlocks,
                sourceHTML: html,
                sourceURL: sourceURL,
                feedContentEncoded: feedContentEncoded,
                feedSummary: feedSummary,
                articleTitle: articleTitle
            )
        }

        if let primaryCandidate, primaryCandidate.text.count > 200 {
            return finalizeExtraction(
                textContent: primaryCandidate.text,
                contentHTML: primaryCandidate.html,
                blocks: extractStructuredContentFragment(from: primaryCandidate.html),
                sourceHTML: html,
                sourceURL: sourceURL,
                feedContentEncoded: feedContentEncoded,
                feedSummary: feedSummary,
                articleTitle: articleTitle
            )
        }

        if let fallbackCandidate, fallbackCandidate.text.count > 200 {
            return finalizeExtraction(
                textContent: fallbackCandidate.text,
                contentHTML: fallbackCandidate.html,
                blocks: extractStructuredContentFragment(from: fallbackCandidate.html),
                sourceHTML: html,
                sourceURL: sourceURL,
                feedContentEncoded: feedContentEncoded,
                feedSummary: feedSummary,
                articleTitle: articleTitle
            )
        }

        if paragraphContent.count > 200 {
            return finalizeExtraction(
                textContent: paragraphContent,
                contentHTML: nil,
                blocks: [.paragraph(AttributedString(paragraphContent))],
                sourceHTML: html,
                sourceURL: sourceURL,
                feedContentEncoded: feedContentEncoded,
                feedSummary: feedSummary,
                articleTitle: articleTitle
            )
        }

        let bestAvailableText = !readabilityResult.textContent.isEmpty
            ? readabilityResult.textContent
            : primaryCandidate?.text ?? fallbackCandidate?.text ?? paragraphContent
        let bestAvailableHTML = !readabilityResult.content.isEmpty
            ? readabilityResult.content
            : primaryCandidate?.html ?? fallbackCandidate?.html
        let bestAvailableBlocks = !readabilityResult.contentBlocks.isEmpty
            ? readabilityResult.contentBlocks
            : bestAvailableHTML.map { extractStructuredContentFragment(from: $0) } ?? fallbackPlainTextBlocks(from: bestAvailableText)

        return finalizeExtraction(
            textContent: bestAvailableText,
            contentHTML: bestAvailableHTML,
            blocks: bestAvailableBlocks,
            sourceHTML: html,
            sourceURL: sourceURL,
            feedContentEncoded: feedContentEncoded,
            feedSummary: feedSummary,
            articleTitle: articleTitle
        )
    }

    // MARK: - Extraction Error Detection (forwarded to ArticleExtractionValidator — Phase 3)

    /// Public entry point. External callers (`finalizeExtraction`'s
    /// derived-error path; tests) keep using
    /// `extractor.detectExtractionError(...)` unchanged.
    func detectExtractionError(from html: String, extractedContent: String) -> ExtractionError {
        extractionValidator.detectExtractionError(from: html, extractedContent: extractedContent)
    }

    private struct ContentCandidate {
        let text: String
        let html: String
    }

    private func finalizeExtraction(
        textContent: String,
        contentHTML: String?,
        blocks: [ContentBlock],
        sourceHTML: String,
        sourceURL: URL? = nil,
        feedContentEncoded: String? = nil,
        feedSummary: String? = nil,
        articleTitle: String? = nil
    ) -> ArticleExtractionResult {
        // Phase 3: post-extraction validation + cleanup all routed
        // through ArticleExtractionValidator.
        let trimmedText = extractionValidator.trimEmbeddedChromeSuffix(from: textContent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var sanitizedBlocks = extractionValidator.sanitizeExtractedBlocks(blocks)
        // Beta-Round-2 #3: drop leading heading when it duplicates the
        // article title — header view already shows it.
        if let articleTitle {
            sanitizedBlocks = extractionValidator.dropLeadingTitleHeading(
                blocks: sanitizedBlocks,
                articleTitle: articleTitle
            )
        }
        let candidateBlockText = rebuildText(from: sanitizedBlocks)
        let resolvedText = extractionValidator.preferredText(
            originalText: trimmedText,
            sanitizedBlockText: candidateBlockText
        )

        // Paywall classification reuses sourceURL + feed-side context
        // for the domain-allowlist and RSS-teaser layers.
        let paywallStatus = paywallDetector.detect(
            in: sourceHTML,
            sourceURL: sourceURL,
            feedContentEncoded: feedContentEncoded,
            feedSummary: feedSummary
        )

        let derivedError: ExtractionError
        if paywallStatus.isHard {
            derivedError = .paywall
        } else {
            derivedError = extractionValidator.detectExtractionError(
                from: sourceHTML,
                extractedContent: resolvedText
            )
        }

        if derivedError == .paywall &&
            extractionValidator.shouldTreatAsChromeOnlyPaywallText(resolvedText) {
            return ArticleExtractionResult(
                content: "",
                contentHTML: nil,
                contentBlocks: [],
                confidenceReport: nil,
                error: .paywall,
                paywallStatus: paywallStatus
            )
        }

        let resolvedBlocks = sanitizedBlocks.isEmpty && !resolvedText.isEmpty
            ? [.paragraph(AttributedString(resolvedText))]
            : sanitizedBlocks

        let confidenceReport = resolvedBlocks.isEmpty
            ? nil
            : contentQualityValidator.evaluateStructuredContent(
                blocks: resolvedBlocks,
                fullText: resolvedText
            )

        return ArticleExtractionResult(
            content: resolvedText,
            contentHTML: contentHTML,
            contentBlocks: resolvedBlocks,
            confidenceReport: confidenceReport,
            error: derivedError,
            paywallStatus: paywallStatus
        )
    }

    private func rebuildText(from blocks: [ContentBlock]) -> String {
        ArticleTextNormalizer.normalizeWhitespace(
            blocks
                .map { plainText(from: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n\n")
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func plainText(from block: ContentBlock) -> String {
        switch block {
        case .paragraph(let text), .blockquote(let text):
            return String(text.characters)
        case .heading(_, let text):
            return String(text.characters)
        case .bulletList(let items), .numberedList(let items):
            return items.map { String($0.characters) }.joined(separator: " ")
        case .image(_, let caption):
            return caption ?? ""
        case .codeBlock(let code):
            return code
        case .horizontalRule:
            return ""
        case .table(let headers, let rows):
            return headers.joined(separator: " ") + " " + rows.flatMap { $0 }.joined(separator: " ")
        case .embed(let html, _):
            return html
        case .video(let url, _):
            return url.absoluteString
        }
    }

    // MARK: - Strategy 1: Primary Extraction

    /// Primary content extraction using SwiftSoup CSS selectors
    func extractContent(from html: String) -> String {
        extractPrimaryCandidate(from: html)?.text ?? ""
    }

    /// Find the first content container with substantial text by trying each CSS selector
    /// Requires > 200 chars of text to avoid decorative chrome that matches the selector
    private func findPrimaryContainer(in document: Document) -> Element? {
        for selector in Self.primaryContainerSelectors {
            guard let element = try? document.select(selector).first() else { continue }
            let text = (try? element.text()) ?? ""
            if text.count > 200 {
                return element
            }
        }
        return nil
    }

    private func extractPrimaryCandidate(from html: String) -> ContentCandidate? {
        guard let document = try? SwiftSoup.parse(html) else { return nil }

        _ = try? document.select("script, style, noscript").remove()

        let containerElement = findPrimaryContainer(in: document) ?? document.body()
        guard let workingElement = containerElement else { return nil }

        cleanWorkingElement(workingElement)

        let text = prepareCandidateText(from: workingElement)
        let candidateHTML = (try? workingElement.html()) ?? ""
        guard !text.isEmpty else { return nil }

        return ContentCandidate(text: text, html: candidateHTML)
    }

    /// Remove semantic chrome and class-token-matched junk inside the working element
    private func cleanWorkingElement(_ workingElement: Element) {
        // Strip 1×1 spacers and known tracker beacons before the broader
        // chrome cleanup so the imageURL extraction below doesn't latch onto
        // a Facebook/Google pixel as the article hero.
        TrackingPixelStripper.strip(from: workingElement)

        // Remove by tag (whole subtrees)
        _ = try? workingElement.select(Self.removeTagSelector).remove()

        // Remove by class token — token-based, NOT substring matching.
        removeClassTokenJunk(in: workingElement)
        removeLikelyChromeClusters(in: workingElement)

        // Remove a few well-known id-based junk containers (whole-id match)
        for element in (try? workingElement.select("[id]").array()) ?? [] {
            guard element.parent() != nil else { continue }
            let idValue = ((try? element.attr("id")) ?? "").lowercased()
            if idValue == "comments" || idValue == "sidebar" || idValue == "nav" {
                try? element.remove()
            }
        }
    }

    /// Remove elements whose class attribute contains a token in `removeClassTokens`.
    /// Splits class names on whitespace, hyphens, and underscores so compound names
    /// like "social-share-list" or "newsletter_signup_form" are caught while still
    /// preserving "article-content-header" (which has no negative tokens).
    private func removeClassTokenJunk(in root: Element) {
        for element in (try? root.select("[class]").array()) ?? [] {
            // Skip if already detached during this pass
            guard element.parent() != nil else { continue }
            let classAttr = (try? element.className()) ?? ""
            let classTokens = Self.tokenize(classAttr)
            if !classTokens.isDisjoint(with: Self.removeClassTokens) {
                try? element.remove()
            }
        }
    }

    private func removeLikelyChromeClusters(in root: Element) {
        let candidates = (try? root.select("div, section, ul, ol, nav, aside").array()) ?? []
        for element in candidates {
            guard element.parent() != nil else { continue }
            if isLikelyChromeCluster(element) {
                try? element.remove()
            }
        }
    }

    private func isLikelyChromeCluster(_ element: Element) -> Bool {
        let text = ((try? element.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let linkElements = (try? element.select("a").array()) ?? []
        let shortLinkCount = linkElements.filter {
            (((try? $0.text()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)).count < 24
        }.count
        let paragraphCount = (try? element.select("p").size()) ?? 0
        let listItemCount = (try? element.select("li").size()) ?? 0
        let classTokens = Self.tokenize((try? element.className()) ?? "")
            .union(Self.tokenize((try? element.attr("id")) ?? ""))
        let textLength = max(text.count, 1)
        let linkTextLength = linkElements.reduce(0) { partialResult, link in
            partialResult + (((try? link.text()) ?? "").count)
        }
        let linkDensity = Double(linkTextLength) / Double(textLength)

        return contentQualityValidator.isLikelyChromeCluster(
            text: text,
            linkCount: linkElements.count,
            shortLinkCount: shortLinkCount,
            listItemCount: listItemCount,
            paragraphCount: paragraphCount,
            linkDensity: linkDensity,
            classTokens: classTokens
        )
    }

    // MARK: - Strategy 2: Fallback Container Extraction

    private func extractFallbackCandidate(from html: String) -> ContentCandidate? {
        guard let document = try? SwiftSoup.parse(html) else { return nil }

        _ = try? document.select("script, style, noscript").remove()

        for selector in Self.fallbackContainerSelectors {
            guard let element = try? document.select(selector).first() else { continue }

            cleanWorkingElement(element)
            let text = prepareCandidateText(from: element)
            let candidateHTML = (try? element.html()) ?? ""

            if text.count > 200 {
                return ContentCandidate(text: text, html: candidateHTML)
            }
        }

        return nil
    }

    private func prepareCandidateText(from element: Element) -> String {
        var text = (try? element.text()) ?? ""
        text = ArticleTextNormalizer.normalizeWhitespace(text)
        text = ArticleTextNormalizer.filterNavigationBullets(text)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Strategy 3: Paragraph-Only Extraction

    private func extractParagraphs(from html: String) -> String {
        guard let document = try? SwiftSoup.parse(html) else { return "" }

        // Strip noise so we don't pull in script-content paragraphs
        _ = try? document.select("script, style, noscript").remove()

        let paragraphs: [String] = (try? document.select("p").array())?
            .compactMap { try? $0.text() }
            .filter { $0.count > 50 }
            ?? []

        let combined = paragraphs.joined(separator: "\n\n")

        // Run the combined text through the same whitespace + nav filtering pipeline
        var text = ArticleTextNormalizer.normalizeWhitespace(combined)
        text = ArticleTextNormalizer.filterNavigationBullets(text)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Pure helpers (forwarded to ArticleTextNormalizer + ArticleImageDiscovery — Phase 1 of split)

    /// Reading-time estimate in minutes. Forwards to
    /// `ArticleTextNormalizer.calculateReadingTime`.
    /// Kept on `ArticleExtractor` because external call sites
    /// (`ArticleFullTextService`, `WaveAppTests`) reach for it via
    /// the extractor instance.
    func calculateReadingTime(_ text: String) -> Int {
        ArticleTextNormalizer.calculateReadingTime(text)
    }

    /// High-res hero-image extraction. Forwards to
    /// `ArticleImageDiscovery.extractHighResImage`.
    /// Kept on `ArticleExtractor` for the same reason.
    func extractHighResImage(from html: String) -> URL? {
        ArticleImageDiscovery.extractHighResImage(from: html)
    }

    /// HTML entity decoder. Forwards to
    /// `ArticleTextNormalizer.decodeHTMLEntities`.
    /// Static + nonisolated so existing call sites in views
    /// (`ReaderView` × 4, `ReaderTranslationTextSource`) stay
    /// callable without changes.
    nonisolated static func decodeHTMLEntities(_ text: String) -> String {
        ArticleTextNormalizer.decodeHTMLEntities(text)
    }

    // MARK: - Structured Content Extraction

    /// Extract structured content blocks from HTML
    /// Preserves headings, blockquotes, lists, and paragraph structure for rich rendering
    func extractStructuredContent(from html: String) -> [ContentBlock] {
        let result = extractBestResult(from: html)
        if !result.contentBlocks.isEmpty {
            return result.contentBlocks
        }
        let fragmentBlocks = extractStructuredContentFragment(from: html)
        if !fragmentBlocks.isEmpty {
            return fragmentBlocks
        }
        if !result.content.isEmpty {
            return [.paragraph(AttributedString(result.content))]
        }
        return []
    }

    /// SwiftSoup-based structured content extraction (fallback method).
    /// Walks the cleaned document body and emits ContentBlocks in document order.
    /// Despite the legacy "Regex" suffix in the name, this no longer uses regex —
    /// the name is preserved to avoid changing the call site signature.
    private func extractStructuredContentFragment(from html: String) -> [ContentBlock] {
        guard let document = try? SwiftSoup.parse(html) else {
            return fallbackPlainTextBlocks(from: html)
        }

        // 0. Strip tracker beacons before any other cleanup so they can't be
        //    accidentally promoted to article images downstream.
        TrackingPixelStripper.strip(from: document)

        // 1. Strip non-content tags everywhere
        _ = try? document.select("script, style, noscript").remove()

        // 2. Strip semantic chrome (nav/header/footer/etc.) globally
        _ = try? document.select(Self.removeTagSelector).remove()

        // 3. Strip elements whose class tokens match the junk list
        removeClassTokenJunk(in: document)
        removeLikelyChromeClusters(in: document)

        // 4. Strip a few well-known metadata elements that aren't class-tagged
        _ = try? document.select("time").remove()

        // 5. Walk from <body> (or document root) and emit blocks in document order
        //    via the ArticleBlockConverter (Phase 2 of the audit split).
        let root: Element = document.body() ?? document
        var blocks: [ContentBlock] = []
        blockConverter.processElement(root, into: &blocks)

        // 6. If nothing was extracted, fall back to plain text as a single paragraph
        if blocks.isEmpty {
            return fallbackPlainTextBlocks(from: html)
        }

        return blocks
    }

    /// Block-walk implementation (`processElement`, `extractListItems`,
    /// `shouldKeepList`, table-assembly, `parseHTMLToAttributedString`)
    /// moved to `ArticleBlockConverter` in Phase 2 of the audit's
    /// recommended ArticleExtractor split. Reachable via the
    /// `blockConverter` property; the public
    /// `extractStructuredContent` entry point above still routes
    /// through here unchanged.

    /// Last-resort fallback: render the entire document as a single paragraph
    private func fallbackPlainTextBlocks(from html: String) -> [ContentBlock] {
        let plainText = extractContent(from: html)
        if plainText.isEmpty {
            return []
        }
        return [.paragraph(AttributedString(plainText))]
    }
}
