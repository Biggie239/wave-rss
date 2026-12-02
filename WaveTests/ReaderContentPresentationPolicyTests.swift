import Testing
import Foundation
@testable import Wave

@MainActor
struct ReaderContentPresentationPolicyTests {

    @Test func choosesStructuredModeForHighConfidenceBlocks() {
        let report = ExtractionConfidenceReport(
            score: 0.88,
            tier: .high,
            reasons: [],
            metrics: .init(
                suspiciousPhraseHits: 0,
                suspiciousBlockCount: 0,
                paragraphCount: 4,
                listCount: 0,
                totalBlockCount: 5,
                linkDensityEstimate: 0.05
            )
        )

        let mode = ReaderContentPresentationPolicy.contentMode(
            hasFullContent: true,
            hasStructuredBlocks: true,
            extractionError: ExtractionError.none,
            confidenceReport: report
        )

        #expect(mode == .structured)
    }

    @Test func choosesStructuredModeWhenPaywallErrorIsStaleButContentIsHighConfidence() {
        let report = ExtractionConfidenceReport(
            score: 1.0,
            tier: .high,
            reasons: [],
            metrics: .init(
                suspiciousPhraseHits: 0,
                suspiciousBlockCount: 0,
                paragraphCount: 16,
                listCount: 2,
                totalBlockCount: 128,
                linkDensityEstimate: 0.0
            )
        )

        let mode = ReaderContentPresentationPolicy.contentMode(
            hasFullContent: true,
            hasStructuredBlocks: true,
            extractionError: .paywall,
            confidenceReport: report
        )

        #expect(mode == .structured)
    }

    @Test func keepsPreviewModeForPaywallWithoutFullContent() {
        let mode = ReaderContentPresentationPolicy.contentMode(
            hasFullContent: false,
            hasStructuredBlocks: false,
            extractionError: .paywall,
            confidenceReport: nil
        )

        #expect(mode == .previewOnly)
    }

    @Test func choosesPlainTextWhenStructuredConfidenceIsLowButTextExists() {
        let report = ExtractionConfidenceReport(
            score: 0.22,
            tier: .low,
            reasons: [.suspiciousPhrases],
            metrics: .init(
                suspiciousPhraseHits: 4,
                suspiciousBlockCount: 2,
                paragraphCount: 0,
                listCount: 3,
                totalBlockCount: 4,
                linkDensityEstimate: 0.42
            )
        )

        let mode = ReaderContentPresentationPolicy.contentMode(
            hasFullContent: true,
            hasStructuredBlocks: true,
            extractionError: ExtractionError.none,
            confidenceReport: report
        )

        #expect(mode == .plainText)
    }

    @Test func autoRevealWhenFullContentArrivesAndReaderIsStillInSummaryMode() {
        #expect(ReaderContentPresentationPolicy.shouldAutoRevealFullContent(
                showFullContent: false,
                hasAutoPresentedFullContent: false,
                fullContent: "Long extracted body"
            ))
    }

    @Test func doesNotAutoRevealWhenAlreadyShowingFullContent() {
        #expect(ReaderContentPresentationPolicy.shouldAutoRevealFullContent(
                showFullContent: true,
                hasAutoPresentedFullContent: false,
                fullContent: "Long extracted body"
            ) == false)
    }

    @Test func doesNotAutoRevealTwiceForSameArticleViewSession() {
        #expect(ReaderContentPresentationPolicy.shouldAutoRevealFullContent(
                showFullContent: false,
                hasAutoPresentedFullContent: true,
                fullContent: "Long extracted body"
            ) == false)
    }
}
