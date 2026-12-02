import Testing
import Foundation
@testable import Wave

@MainActor
struct ReadingTimeRemainingTests {

    // MARK: - minutesRemaining(totalWordCount:scrollProgress:)

    @Test func returnsFullDurationAtTopOfArticle() {
        // 1190 words / 238 wpm = 5 min — at progress 0 the full duration
        // is still ahead.
        #expect(ReadingTimeRemaining.minutesRemaining(totalWordCount: 1190, scrollProgress: 0) == 5)
    }

    @Test func returnsZeroAtBottom() {
        #expect(ReadingTimeRemaining.minutesRemaining(totalWordCount: 1190, scrollProgress: 1.0) == 0)
    }

    @Test func halfwayThroughLeavesHalfDurationAhead() {
        // 2380 words / 238 wpm = 10 min total, 5 min ahead at progress 0.5
        #expect(ReadingTimeRemaining.minutesRemaining(totalWordCount: 2380, scrollProgress: 0.5) == 5)
    }

    @Test func clampsScrollProgressAboveOne() {
        #expect(ReadingTimeRemaining.minutesRemaining(totalWordCount: 1000, scrollProgress: 1.5) == 0)
    }

    @Test func clampsScrollProgressBelowZero() {
        // 952 / 238 = 4 min — same as progress 0
        #expect(ReadingTimeRemaining.minutesRemaining(totalWordCount: 952, scrollProgress: -0.3) == 4)
    }

    @Test func zeroWordCountReturnsZero() {
        #expect(ReadingTimeRemaining.minutesRemaining(totalWordCount: 0, scrollProgress: 0.5) == 0)
    }

    @Test func respectsCustomWordsPerMinute() {
        // 200 wpm preserves backward compat with the legacy
        // ArticleExtractor.calculateReadingTime constant.
        #expect(ReadingTimeRemaining.minutesRemaining(
                totalWordCount: 1000,
                scrollProgress: 0,
                wordsPerMinute: 200
            ) == 5)
    }

    // MARK: - wordCount(in:)

    @Test func wordCountSplitsOnWhitespaceAndNewlines() {
        #expect(ReadingTimeRemaining.wordCount(in: "Hello world\nthis is a test") == 6)
    }

    @Test func wordCountIgnoresMultipleSpaces() {
        #expect(ReadingTimeRemaining.wordCount(in: "  Hello   world   ") == 2)
    }

    @Test func wordCountReturnsZeroForEmptyString() {
        #expect(ReadingTimeRemaining.wordCount(in: "") == 0)
        #expect(ReadingTimeRemaining.wordCount(in: "   ") == 0)
    }

    // MARK: - String overload

    @Test func stringOverloadComposesWordCountAndMinutes() {
        let body = String(repeating: "word ", count: 1190)  // 1190 words
        #expect(ReadingTimeRemaining.minutesRemaining(in: body, scrollProgress: 0) == 5)
    }
}
