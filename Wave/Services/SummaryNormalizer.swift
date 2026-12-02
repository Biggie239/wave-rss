import Foundation

/// Normalizes the raw `Article.summary` text into a uniform preview
/// string that fits the article-card layout (~1.5 to 2 lines @ 15pt).
///
/// Different feeds ship wildly different shapes in `<description>` /
/// Atom `<summary>` — Daring Fireball ships a 20-character blurb,
/// Engadget ships the full first paragraph, WordPress feeds glue a
/// "Continue reading…" footer onto a `[…]`-truncated teaser. Without
/// normalization the article cards look inconsistent: some empty,
/// some overflowing mid-word at the `lineLimit(2)` cut, some carrying
/// chrome the publisher meant for the page footer.
///
/// The pass is intentionally idempotent and side-effect-free so it can
/// run at display time on already-stored data (no migration needed).
enum SummaryNormalizer {

    // MARK: - Tunables

    /// Hard upper bound. Roughly two visible lines at 15pt on iPhone
    /// list-card width, with headroom for short rendering shifts.
    static let maxCharacters = 280

    /// When a sentence terminator lands inside this trailing window,
    /// truncate there for a clean cut. Window is intentionally generous
    /// so we don't keep paragraph-length summaries un-cut.
    static let sentenceCutSearchWindow = 120

    /// Below this character count the result reads as a stub line in
    /// the card layout — return `nil` and let the card hide the
    /// summary row entirely instead of rendering a half-empty preview.
    static let minCharacters = 40

    // MARK: - Trailer patterns

    /// Common publisher-side trailers that should never reach the
    /// reader. Patterns are anchored to the end of the string and
    /// match case-insensitively. Kept conservative — anything that
    /// risks chopping legitimate content stays out of the list.
    private static let trailerPatterns: [String] = [
        // WordPress "The post X appeared first on Y." footer (extremely
        // common — Jetpack adds it automatically to RSS feeds).
        #"(?i)\s*the (post|article) .+ appeared first on .+?\.?\s*$"#,
        // English "Read more / Continue reading" tails, optionally with
        // an arrow / ellipsis decoration.
        #"(?i)\s*(read more|continue reading)( the (post|article))?[\s\.…→»>]*$"#,
        // German equivalents.
        #"(?i)\s*(weiterlesen|mehr lesen)[\s\.…→»>]*$"#,
        // Bracketed truncation indicator: "[…]" / "[...]" / "[. . .]"
        #"\s*\[\s*[…\.\s]+\s*\]\s*$"#,
        // Bare ellipsis-as-trailer that some feeds append.
        #"\s*…\s*(read more|weiterlesen)?\s*$"#
    ]

    // MARK: - Entry point

    static func normalize(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }

        var working = collapseWhitespace(raw)
        working = stripTrailers(working)
        working = working.trimmingCharacters(in: .whitespacesAndNewlines)

        guard working.count >= minCharacters else { return nil }

        if working.count > maxCharacters {
            working = truncate(working)
        }

        return working
    }

    // MARK: - Helpers

    private static func collapseWhitespace(_ input: String) -> String {
        var s = input
            .replacingOccurrences(of: "\u{00A0}", with: " ")  // NBSP
            .replacingOccurrences(of: "\u{200B}", with: "")   // zero-width space
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
        // Loop instead of single regex — keeps the dependency surface
        // tiny and the input is already short.
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s
    }

    private static func stripTrailers(_ input: String) -> String {
        var s = input
        // Iterate twice — feeds occasionally chain two trailers
        // ("Read more → The post X appeared first on Y").
        for _ in 0..<2 {
            for pattern in trailerPatterns {
                if let range = s.range(of: pattern, options: [.regularExpression]) {
                    s.removeSubrange(range)
                }
            }
        }
        return s
    }

    /// Hard-cap at `maxCharacters`. Prefer to land on a sentence end
    /// inside `sentenceCutSearchWindow`; otherwise cut at the last
    /// word boundary and append `…`.
    private static func truncate(_ input: String) -> String {
        let cap = input.index(input.startIndex, offsetBy: maxCharacters)
        let head = String(input[..<cap])
        let windowStart = head.index(head.endIndex,
                                     offsetBy: -min(sentenceCutSearchWindow, head.count))

        // Look for the last sentence-terminating punctuation followed
        // by a space — avoids cutting inside abbreviations like "U.S."
        // or "vs.". The trailing-space test is a cheap proxy for a
        // proper sentence-segmenter.
        if let sentenceEnd = lastSentenceEndIndex(in: head[windowStart...]) {
            let cut = head.index(after: sentenceEnd)
            return String(head[..<cut]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let lastSpace = head.lastIndex(of: " ") {
            return String(head[..<lastSpace]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }

        return head.trimmingCharacters(in: .whitespacesAndNewlines) + "…"
    }

    private static func lastSentenceEndIndex(in slice: Substring) -> String.Index? {
        var lastValid: String.Index?
        var idx = slice.startIndex
        while idx < slice.endIndex {
            let char = slice[idx]
            if char == "." || char == "!" || char == "?" {
                let next = slice.index(after: idx)
                let endsSlice = next == slice.endIndex
                let followedBySpace = !endsSlice && slice[next] == " "
                if endsSlice || followedBySpace {
                    lastValid = idx
                }
            }
            idx = slice.index(after: idx)
        }
        return lastValid
    }
}
