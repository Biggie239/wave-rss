import Testing
import Foundation
@testable import Wave

@MainActor
struct PullQuoteHeuristicTests {

    @Test func shortSingleLineQuoteIsPullQuote() {
        let text = "The future is already here — it's just not very evenly distributed."
        #expect(PullQuoteHeuristic.isPullQuote(text))
    }

    @Test func veryShortQuoteIsNotPullQuote() {
        // Below minimum char count — would look orphaned.
        #expect(PullQuoteHeuristic.isPullQuote("Yes.") == false)
    }

    @Test func longQuoteIsNotPullQuote() {
        let text = String(repeating: "long sustained citation that runs and runs ", count: 10)
        #expect(PullQuoteHeuristic.isPullQuote(text) == false)
    }

    @Test func multiLineQuoteIsNotPullQuote() {
        // Multi-line indicates dialogue, list-in-blockquote, or stanza —
        // none of which read well as a centered pull-quote.
        let text = "First line of dialogue.\nSecond line of reply."
        #expect(PullQuoteHeuristic.isPullQuote(text) == false)
    }

    @Test func trimmableWhitespaceCountsTowardLength() {
        let text = "   \n  ok  \n  "
        // After trim only "ok" — below minimum.
        #expect(PullQuoteHeuristic.isPullQuote(text) == false)
    }

    @Test func quoteWithBulletMarkerIsNotPullQuote() {
        let text = "• Item one — citation: with marker"
        #expect(PullQuoteHeuristic.isPullQuote(text) == false)
    }

    @Test func regularSentenceWithEmDashStillCounts() {
        // Em-dashes appear in legitimate pull-quotes (attribution); only
        // the bullet/dialog combination disqualifies.
        let text = "We shape our tools — and thereafter our tools shape us."
        #expect(PullQuoteHeuristic.isPullQuote(text))
    }
}
