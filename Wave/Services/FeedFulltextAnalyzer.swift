import Foundation

/// Phase 1 fast-path heuristic that decides whether a feed item's
/// `contentEncoded` HTML already carries the full article body. When it does,
/// `FeedManager.extractFullContent` can skip the web-fetch + ArticleExtractor
/// round-trip and operate directly on the feed payload.
///
/// Optimised for Volltext-Feeds (Daring Fireball, Stratechery, most
/// Substacks, many Atom-with-content publishers). For truncated feeds —
/// the typical WordPress pattern with a short `<description>` and no body
/// in the item — the analyzer correctly says "fetch the page" so the
/// existing extraction pipeline runs.
nonisolated struct FeedFulltextAnalyzer {

    // MARK: - Tunables

    /// Minimum stripped-text length below which content is treated as a
    /// teaser. 1500 chars ≈ 250 words, the lower bound of a substantive
    /// article (Brysbaert 2019: 250 words ≈ 1 minute reading time).
    static let minPlainTextLength = 1500

    /// Minimum number of `<p>` opening tags. Real articles almost always
    /// have ≥4 paragraphs even when short; teasers usually have 0–2. This
    /// also catches the "1500 chars in a single giant `<p>`" anti-pattern
    /// (some Atom feeds with `type="text"` content) because that case has
    /// exactly one `<p>`, well below the threshold.
    static let minParagraphCount = 4

    /// Maximum link-text-to-total-text ratio. Above this the item is more
    /// likely a link-farm / round-up teaser than a self-contained article.
    static let maxLinkDensity = 0.35

    /// Phrases that signal the feed deliberately truncated the body and
    /// expects the reader to follow the link. Matched case-insensitively
    /// against the stripped plain text so HTML-entity-encoded variants
    /// (`&hellip;`) are caught after `HTMLStripper.decodeHTMLEntities`.
    private static let truncationMarkers: [String] = [
        "[…]",
        "[...]",
        "read more",
        "continue reading",
        "weiterlesen",
        "mehr lesen",
        "weiter lesen"
    ]

    // MARK: - Entry Point

    /// Returns `true` when the HTML passes every heuristic check and is
    /// considered safe to use as the full article body without web fetch.
    func looksFull(_ html: String) -> Bool {
        guard !html.isEmpty else { return false }

        let plainText = HTMLStripper.stripHTML(html)
        guard plainText.count >= Self.minPlainTextLength else { return false }

        let paragraphCount = countMatches(in: html, pattern: "<p[\\s>]")
        guard paragraphCount >= Self.minParagraphCount else { return false }

        guard linkDensity(html: html, plainTextLength: plainText.count) < Self.maxLinkDensity else {
            return false
        }

        guard !hasTruncationMarker(in: plainText) else { return false }

        // Trailing ellipsis on the last 100 chars is the most reliable
        // narrow-window signal for "the publisher cut me off here". Mid-text
        // ellipses are stylistic and shouldn't disqualify a 5000-char body.
        if hasTrailingEllipsis(in: plainText) {
            return false
        }

        return true
    }

    // MARK: - Heuristics

    private func countMatches(in text: String, pattern: String) -> Int {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return 0
        }
        return regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
    }

    private func linkDensity(html: String, plainTextLength: Int) -> Double {
        guard plainTextLength > 0 else { return 0 }
        let pattern = "<a[^>]*>([^<]*)</a>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
            return 0
        }
        let matches = regex.matches(in: html, range: NSRange(html.startIndex..., in: html))
        let linkTextLength = matches.reduce(0) { partial, match -> Int in
            guard match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: html) else { return partial }
            return partial + html[range].count
        }
        return Double(linkTextLength) / Double(plainTextLength)
    }

    private func hasTruncationMarker(in plainText: String) -> Bool {
        let lowered = plainText.lowercased()
        return Self.truncationMarkers.contains { lowered.contains($0) }
    }

    private func hasTrailingEllipsis(in plainText: String) -> Bool {
        let trimmed = plainText.trimmingCharacters(in: .whitespacesAndNewlines)
        let tailWindow = trimmed.suffix(100)
        // Trailing "…", "...", or punctuation followed by closing markers
        // like "[continued]" / "(continued)" all count as cuts.
        return tailWindow.hasSuffix("…")
            || tailWindow.hasSuffix("...")
            || tailWindow.lowercased().contains("[continued]")
            || tailWindow.lowercased().contains("(continued)")
    }
}
