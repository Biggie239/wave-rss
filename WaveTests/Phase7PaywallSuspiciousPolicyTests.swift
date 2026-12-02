import Testing
import Foundation
@testable import Wave

@MainActor
struct Phase7PaywallSuspiciousPolicyTests {

    // MARK: - Beta-Round-1 #2 regression

    @Test func paywallWithSuspiciousPhrasesRoutesToPreviewOnly() {
        // Android Police shape: paywall detected + the "extracted body"
        // is actually newsletter signup chrome (suspicious >= 2).
        // Phase 7: route to .previewOnly so the user doesn't see the
        // chrome text rendered as if it were the article.
        let report = ExtractionConfidenceReport(
            score: 0.5,
            tier: .medium,
            reasons: [.suspiciousPhrases],
            metrics: .init(
                suspiciousPhraseHits: 2,
                suspiciousBlockCount: 1,
                paragraphCount: 1,
                listCount: 0,
                totalBlockCount: 1,
                linkDensityEstimate: 0.0
            )
        )
        let mode = ReaderContentPresentationPolicy.contentMode(
            hasFullContent: true,
            hasStructuredBlocks: false,
            extractionError: .paywall,
            confidenceReport: report
        )
        #expect(mode == .previewOnly)
    }

    @Test func paywallWithoutSuspiciousPhrasesStillUsesNormalRendering() {
        // When the paywall classification fires but the actual extracted
        // text looks substantive (low suspicious-phrase count), keep the
        // existing rendering — Phase 7 only intercepts the chrome case.
        let report = ExtractionConfidenceReport(
            score: 0.95,
            tier: .high,
            reasons: [],
            metrics: .init(
                suspiciousPhraseHits: 0,
                suspiciousBlockCount: 0,
                paragraphCount: 12,
                listCount: 1,
                totalBlockCount: 14,
                linkDensityEstimate: 0.05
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

    @Test func suspiciousPhrasesWithoutPaywallDoesNotForcePreviewOnly() {
        // Suspicious phrases alone (without paywall) shouldn't trigger
        // the new gate — affiliate disclosures and other low-grade
        // chrome should still render via the standard plain-text path.
        let report = ExtractionConfidenceReport(
            score: 0.5,
            tier: .medium,
            reasons: [.suspiciousPhrases],
            metrics: .init(
                suspiciousPhraseHits: 3,
                suspiciousBlockCount: 1,
                paragraphCount: 4,
                listCount: 1,
                totalBlockCount: 6,
                linkDensityEstimate: 0.1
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
}
