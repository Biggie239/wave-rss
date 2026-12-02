import Foundation

/// Calculates "N min left" for the reader's progress indicator.
/// Brysbaert (2019) meta-analysis of 190 studies + 18,573 participants
/// puts adult silent reading at **238 words/minute** — used as the
/// default WPM here (the legacy `ArticleExtractor.calculateReadingTime`
/// uses 200 wpm, kept untouched for backward compatibility with stored
/// `Article.estimatedReadingMinutes`).
///
/// Pure function so the result updates 60 Hz without allocating during
/// scroll.
enum ReadingTimeRemaining {

    /// Adult silent reading speed (Brysbaert 2019).
    static let defaultWordsPerMinute = 238

    /// Returns the rounded number of minutes still ahead of the reader.
    ///
    /// - Parameters:
    ///   - totalWordCount: total word count of the article body. Pre-
    ///     computed once (e.g. from `ArticleExtractor.calculateReadingTime`)
    ///     and passed in to avoid re-tokenizing on every scroll tick.
    ///   - scrollProgress: 0.0 (top) … 1.0 (bottom). Values outside the
    ///     range get clamped.
    ///   - wordsPerMinute: read speed override; defaults to 238.
    /// - Returns: minutes remaining, never negative, minimum 0 when the
    ///   reader has reached the bottom.
    static func minutesRemaining(
        totalWordCount: Int,
        scrollProgress: Double,
        wordsPerMinute: Int = ReadingTimeRemaining.defaultWordsPerMinute
    ) -> Int {
        guard totalWordCount > 0, wordsPerMinute > 0 else { return 0 }
        let clampedProgress = min(max(scrollProgress, 0), 1)
        let remainingWords = Double(totalWordCount) * (1 - clampedProgress)
        let minutes = remainingWords / Double(wordsPerMinute)
        // Round-half-up but never below 0; "0 min" is the natural way to
        // indicate "you're at the end" without flickering between 0 and 1.
        return max(0, Int(minutes.rounded(.toNearestOrAwayFromZero)))
    }

    /// Tokenises plain text into words. Single source of truth for the
    /// word-count input to `minutesRemaining(totalWordCount:…)` — splits
    /// on Unicode whitespace + newlines and drops empty tokens.
    static func wordCount(in text: String) -> Int {
        text
            .split { $0.isWhitespace || $0.isNewline }
            .count
    }

    /// Convenience that combines `wordCount(in:)` + `minutesRemaining(…)`
    /// for callers that only have the article body string handy.
    static func minutesRemaining(
        in text: String,
        scrollProgress: Double,
        wordsPerMinute: Int = ReadingTimeRemaining.defaultWordsPerMinute
    ) -> Int {
        minutesRemaining(
            totalWordCount: wordCount(in: text),
            scrollProgress: scrollProgress,
            wordsPerMinute: wordsPerMinute
        )
    }
}
