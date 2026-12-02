import Foundation
import SwiftSoup

/// Post-extraction validation + cleanup extracted from
/// `ArticleExtractor` — Phase 3 of the audit's recommended split
/// ("DOM cleanup, candidate scoring, block conversion, **quality
/// validation**"). Owns:
/// - **Error classification**: paywall vs. JavaScript-required vs.
///   insufficient-content vs. clean.
/// - **Block sanitization**: pruning embedded chrome suffixes, drop-
///   block heuristics for leading / trailing nav-y blocks, and the
///   leading-title-heading dedup.
/// - **Text-vs-blocks resolution**: choosing whether the strategy's
///   raw text or the sanitized block-rebuilt text should be the
///   final body string.
///
/// Naming: deliberately not `ArticleQualityValidator` to avoid
/// collision with the existing `ContentQualityValidator`. This
/// service depends on that one — it's the application of
/// validator heuristics to a specific extraction result, not the
/// scoring itself.
nonisolated struct ArticleExtractionValidator {

    // MARK: - Dependencies

    /// Provides chrome-text / chrome-cluster / suspicious-term
    /// classification. Stateless; safe to share or instantiate.
    let contentQualityValidator: ContentQualityValidator

    /// Soft / hard paywall classification used by
    /// `detectExtractionError`. Stateless.
    let paywallDetector: PaywallDetector

    init(
        contentQualityValidator: ContentQualityValidator = ContentQualityValidator(),
        paywallDetector: PaywallDetector = PaywallDetector()
    ) {
        self.contentQualityValidator = contentQualityValidator
        self.paywallDetector = paywallDetector
    }

    // MARK: - Error detection

    /// Classify an extraction outcome into one of the
    /// `ExtractionError` cases. Order matters: hard paywall short-
    /// circuits everything; JS-required is checked next; finally a
    /// raw-content-length floor catches `.insufficientContent`.
    /// Soft paywalls don't surface here — callers that need richer
    /// state read the `paywallStatus` on the full
    /// `ArticleExtractionResult`.
    func detectExtractionError(from html: String, extractedContent: String) -> ExtractionError {
        if paywallDetector.detect(in: html).isHard {
            return .paywall
        }
        if detectJavaScriptRequired(in: html) {
            return .javascriptRequired
        }
        if extractedContent.count < 200 {
            return .insufficientContent
        }
        return .none
    }

    /// Heuristic: many `<script>` tags + few content-bearing tags
    /// suggests a JavaScript-rendered SPA where our static-fetch
    /// pipeline can't see the article body.
    func detectJavaScriptRequired(in html: String) -> Bool {
        guard let document = try? SwiftSoup.parse(html) else { return false }
        let scriptCount = (try? document.select("script").size()) ?? 0
        let contentCount = (try? document.select("article, main, p").size()) ?? 0
        return scriptCount > 10 && contentCount < 5
    }

    // MARK: - Paywall-text classification

    /// True when the extracted text looks like a paywall stub —
    /// short, full of suspicious chrome terms, no substantive
    /// article sentence. Used to clamp paywall results to
    /// `.previewOnly` so the Reader doesn't render the chrome as if
    /// it were body content.
    func shouldTreatAsChromeOnlyPaywallText(_ text: String) -> Bool {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedText = trimmedText
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()

        if trimmedText.count < 300 &&
            (normalizedText.contains("subscribe to read") ||
             normalizedText.contains("subscription required") ||
             normalizedText.contains("unlock this article")) {
            return true
        }

        if trimmedText.count < 300 &&
            contentQualityValidator.suspiciousTermHits(in: trimmedText) >= 3 {
            return true
        }

        guard contentQualityValidator.isLikelyChromeText(trimmedText) else {
            return false
        }

        let hasHardChromeAction = [
            "jump to",
            "watch free",
            "watch from anywhere"
        ].contains { normalizedText.contains($0) }

        guard hasHardChromeAction else {
            return false
        }

        if containsSubstantiveArticleSentence(trimmedText) {
            return false
        }

        if trimmedText.count < 500 {
            return true
        }

        let wordCount = trimmedText
            .split { $0.isWhitespace || $0.isNewline }
            .count
        let suspiciousHits = contentQualityValidator.suspiciousTermHits(in: trimmedText)

        return wordCount < 120 && suspiciousHits >= 6
    }

    /// True when the text contains at least one sentence that's
    /// long enough (≥90 chars), free of chrome / suspicious terms,
    /// and not flagged as chrome-text by the validator.
    func containsSubstantiveArticleSentence(_ text: String) -> Bool {
        let sentenceSeparators = CharacterSet(charactersIn: ".!?\n")
        let sentences = text.components(separatedBy: sentenceSeparators)

        return sentences.contains { sentence in
            let trimmedSentence = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmedSentence.count >= 90 &&
                contentQualityValidator.suspiciousTermHits(in: trimmedSentence) == 0 &&
                !contentQualityValidator.isLikelyChromeText(trimmedSentence)
        }
    }

    // MARK: - Text-vs-block resolution

    /// Pick the better of two candidate texts: the strategy's raw
    /// text vs. the sanitized block-rebuilt text. Prefers the
    /// sanitized version when:
    /// - it's substantially long enough AND has fewer suspicious
    ///   terms, or
    /// - it differs meaningfully from the original AND keeps enough
    ///   of the length, or
    /// - the original is flagged chrome-text but the sanitized
    ///   version isn't.
    /// Otherwise the original wins.
    func preferredText(originalText: String, sanitizedBlockText: String) -> String {
        let trimmedOriginal = originalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSanitized = sanitizedBlockText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedSanitized.isEmpty else { return trimmedOriginal }

        let originalSuspiciousHits = contentQualityValidator.suspiciousTermHits(in: trimmedOriginal)
        let sanitizedSuspiciousHits = contentQualityValidator.suspiciousTermHits(in: trimmedSanitized)
        let minimumLength = max(180, Int(Double(trimmedOriginal.count) * 0.55))

        if trimmedSanitized.count >= minimumLength && sanitizedSuspiciousHits < originalSuspiciousHits {
            return trimmedSanitized
        }

        if trimmedSanitized != trimmedOriginal &&
            trimmedSanitized.count >= minimumLength &&
            trimmedOriginal.count - trimmedSanitized.count >= 30 {
            return trimmedSanitized
        }

        if contentQualityValidator.isLikelyChromeText(trimmedOriginal) &&
            !contentQualityValidator.isLikelyChromeText(trimmedSanitized) &&
            trimmedSanitized.count >= 120 {
            return trimmedSanitized
        }

        return trimmedOriginal
    }

    // MARK: - Leading-title heading dedup

    /// Drops the first `.heading` block when it fuzzy-matches the
    /// article title — the page `<h1>` repeating what the
    /// `ReaderView` header already shows. Conservative: only the
    /// first heading is checked; only when both texts are non-empty;
    /// match is a normalised substring relationship covering
    /// "Title" vs. "Title — Subtitle" shapes without false-positives
    /// on partial overlap.
    func dropLeadingTitleHeading(blocks: [ContentBlock], articleTitle: String) -> [ContentBlock] {
        let normalizedTitle = Self.normalizedHeadingText(articleTitle)
        guard !normalizedTitle.isEmpty else { return blocks }

        guard let firstHeadingIndex = blocks.firstIndex(where: { block in
            if case .heading = block { return true }
            return false
        }) else {
            return blocks
        }

        guard case .heading(_, let headingText) = blocks[firstHeadingIndex] else {
            return blocks
        }
        let normalizedHeading = Self.normalizedHeadingText(String(headingText.characters))
        guard !normalizedHeading.isEmpty else { return blocks }

        let isDuplicate = normalizedHeading == normalizedTitle
            || normalizedHeading.contains(normalizedTitle)
            || normalizedTitle.contains(normalizedHeading)
        guard isDuplicate else { return blocks }

        var result = blocks
        result.remove(at: firstHeadingIndex)
        return result
    }

    /// Lowercase + diacritic-fold + collapse-whitespace + trim.
    /// Pure transform; static so unit tests can hit it directly.
    nonisolated static func normalizedHeadingText(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    // MARK: - Block sanitization

    /// Top-level block-pruning entry. Three passes:
    /// 1. `compactMap(pruneEmbeddedChrome)` — strip Verge-style
    ///    "Posts from this author…" suffixes embedded in
    ///    paragraphs / lists.
    /// 2. Filter out leading blocks that are pure chrome.
    /// 3. Strip trailing nav-link lists and chrome blocks until the
    ///    article ends on substantive content.
    func sanitizeExtractedBlocks(_ blocks: [ContentBlock]) -> [ContentBlock] {
        guard !blocks.isEmpty else { return [] }

        var sanitized = blocks
            .compactMap(pruneEmbeddedChrome)
            .filter { !shouldDropBlock($0, trailing: false) }

        while let last = sanitized.last,
              shouldDropTrailingBlock(
                last,
                precedingSubstantiveBlockCount: sanitized.dropLast().filter(isSubstantiveTextBlock).count
              ) {
            sanitized.removeLast()
        }

        while let first = sanitized.first, shouldDropLeadingBlock(first) {
            sanitized.removeFirst()
        }

        return sanitized
    }

    /// Strip embedded-chrome suffixes from a single block. Returns
    /// `nil` when the block becomes empty after pruning.
    func pruneEmbeddedChrome(from block: ContentBlock) -> ContentBlock? {
        switch block {
        case .paragraph(let text):
            return prunedAttributedText(text).map(ContentBlock.paragraph)
        case .blockquote(let text):
            return prunedAttributedText(text).map(ContentBlock.blockquote)
        case .bulletList(let items):
            let prunedItems = items.compactMap(prunedAttributedText)
            return prunedItems.isEmpty ? nil : .bulletList(prunedItems)
        case .numberedList(let items):
            let prunedItems = items.compactMap(prunedAttributedText)
            return prunedItems.isEmpty ? nil : .numberedList(prunedItems)
        default:
            return block
        }
    }

    /// Trim Verge-style "Posts from this author will be added…"
    /// suffixes off an attributed-string block. Returns `nil` when
    /// the result would be empty; the original `text` (unchanged)
    /// when no suffix was found; the trimmed plain-text rewrap
    /// otherwise (loses inline formatting on the trailing portion,
    /// which is what we want — the original formatting from chrome
    /// suffixes isn't worth preserving).
    func prunedAttributedText(_ text: AttributedString) -> AttributedString? {
        let plainText = String(text.characters)
        let prunedText = trimEmbeddedChromeSuffix(from: plainText)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !prunedText.isEmpty else { return nil }
        guard prunedText != plainText else { return text }

        return AttributedString(prunedText)
    }

    /// Trims everything from the earliest known chrome-marker
    /// substring onward. Conservative: only trims when at least 120
    /// chars survive in front, otherwise the whole text is kept
    /// (avoids slicing off a real article that happens to mention
    /// one of the markers).
    func trimEmbeddedChromeSuffix(from text: String) -> String {
        let earliestRange = Self.embeddedChromeSuffixMarkers
            .compactMap { marker in
                text.range(of: marker, options: [.caseInsensitive, .diacriticInsensitive])
            }
            .min { first, second in
                first.lowerBound < second.lowerBound
            }

        guard let earliestRange else { return text }

        let prefix = String(text[..<earliestRange.lowerBound])
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard prefix.count >= 120 else {
            return text
        }
        return prefix
    }

    /// Substrings that mark a "Verge-style follow-this-topic" suffix
    /// embedded in an article body. Case- and diacritic-insensitive.
    private static let embeddedChromeSuffixMarkers: [String] = [
        "posts from this author will be added",
        "posts from this topic will be added",
        "follow topics and authors",
        "add topics and authors",
        "will be added to your daily email digest and your homepage feed"
    ]

    // MARK: - Drop-block heuristics

    /// Trailing-block pruning: drop nav-link lists / chrome blocks
    /// at the end of the article. More aggressive than
    /// `shouldDropLeadingBlock` because trailing chrome is the
    /// dominant cause of "Reader shows the related-articles list as
    /// part of the body" complaints.
    func shouldDropTrailingBlock(
        _ block: ContentBlock,
        precedingSubstantiveBlockCount: Int
    ) -> Bool {
        if shouldDropBlock(block, trailing: true) {
            return true
        }

        guard precedingSubstantiveBlockCount >= 2 else {
            return false
        }

        switch block {
        case .bulletList(let items):
            return isLikelyTrailingRelatedLinkList(items.map { String($0.characters) })
        case .numberedList(let items):
            return isLikelyTrailingRelatedLinkList(items.map { String($0.characters) })
        case .table(let headers, let rows):
            return headers.isEmpty && isLikelyTrailingRelatedLinkList(rows.flatMap { $0 })
        default:
            return false
        }
    }

    /// Leading-block pruning: drop chrome blocks before article
    /// content begins. Used for blocks that appear *before* any
    /// substantive content; less aggressive than the trailing path.
    func shouldDropLeadingBlock(_ block: ContentBlock) -> Bool {
        switch block {
        case .bulletList, .numberedList, .table:
            return shouldDropBlock(block, trailing: false)
        case .paragraph, .blockquote, .heading:
            return shouldDropBlock(block, trailing: false)
        default:
            return false
        }
    }

    /// Generic chrome-text test: drop when the block's plain text
    /// is flagged chrome by the validator, or when it has ≥2
    /// suspicious terms. The trailing path additionally drops
    /// short blocks (<260 chars) with even one suspicious term —
    /// that's how things like "Read also: …" footers get caught.
    func shouldDropBlock(_ block: ContentBlock, trailing: Bool) -> Bool {
        let text = Self.plainText(from: block)
        let normalizedText = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if normalizedText.isEmpty {
            return false
        }

        if contentQualityValidator.isLikelyChromeText(normalizedText) {
            return true
        }

        let suspiciousHits = contentQualityValidator.suspiciousTermHits(in: normalizedText)
        if suspiciousHits >= 2 {
            return true
        }

        if trailing && suspiciousHits >= 1 {
            switch block {
            case .heading, .bulletList, .numberedList, .table:
                return true
            case .paragraph, .blockquote:
                return normalizedText.count < 260
            default:
                return false
            }
        }

        return false
    }

    /// True when a list / table looks like a trailing
    /// "related articles" / "more on this topic" link cluster:
    /// every entry is short (≤90 chars) and none reads like a real
    /// article sentence (no `.!?:`).
    func isLikelyTrailingRelatedLinkList(_ entries: [String]) -> Bool {
        let normalizedEntries = entries
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard normalizedEntries.count >= 2 else {
            return false
        }

        let shortEntryCount = normalizedEntries.filter { $0.count <= 90 }.count
        let sentenceLikeCount = normalizedEntries.filter {
            $0.contains(".") || $0.contains("!") || $0.contains("?") || $0.contains(":")
        }.count

        if shortEntryCount == normalizedEntries.count && sentenceLikeCount == 0 {
            return true
        }
        return shortEntryCount >= max(2, normalizedEntries.count - 1) && sentenceLikeCount == 0
    }

    /// True when a block carries enough text to count as
    /// substantive. Used by the trailing-pruner's "must have ≥2
    /// substantive blocks before me" guard.
    func isSubstantiveTextBlock(_ block: ContentBlock) -> Bool {
        switch block {
        case .paragraph(let text), .blockquote(let text):
            return String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines).count >= 80
        case .heading(_, let text):
            return !String(text.characters).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default:
            return false
        }
    }

    // MARK: - Block plain-text extraction (file-private)

    /// Pure plain-text extraction from a `ContentBlock`. Matches
    /// `ArticleExtractor.plainText(from:)` — duplicated rather than
    /// shared because this is a 15-line switch and Phase 3 ought
    /// not introduce a new shared module just for it. Phase 4 (if
    /// it ever happens) could promote this to `ContentBlock+Text.swift`.
    nonisolated static func plainText(from block: ContentBlock) -> String {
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
}
