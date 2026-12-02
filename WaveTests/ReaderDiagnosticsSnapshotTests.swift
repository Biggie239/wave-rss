import Testing
import Foundation
@testable import Wave

@MainActor
struct ReaderDiagnosticsSnapshotTests {

    @Test func snapshotFormatsStructuredHighConfidenceState() {
        let report = ExtractionConfidenceReport(
            score: 0.91,
            tier: .high,
            reasons: [],
            metrics: .init(
                suspiciousPhraseHits: 0,
                suspiciousBlockCount: 0,
                paragraphCount: 5,
                listCount: 1,
                totalBlockCount: 7,
                linkDensityEstimate: 0.08
            )
        )

        let snapshot = ReaderDiagnosticsSnapshot(
            mode: .structured,
            confidenceReport: report,
            extractionError: ExtractionError.none,
            hasFullContent: true,
            hasStructuredBlocks: true
        )

        #expect(snapshot.compactLabel == "structured • high • 91%")
        #expect(snapshot.detailLines.contains("error: none"))
        #expect(snapshot.detailLines.contains("content: full=true blocks=true"))
        #expect(snapshot.detailLines.contains("metrics: blocks=7 paragraphs=5 lists=1 suspicious=0"))
        #expect(snapshot.detailLines.contains("reasons: clean"))
    }

    @Test func snapshotFormatsMissingConfidenceAndPaywallState() {
        let snapshot = ReaderDiagnosticsSnapshot(
            mode: .previewOnly,
            confidenceReport: nil,
            extractionError: .paywall,
            hasFullContent: false,
            hasStructuredBlocks: false
        )

        #expect(snapshot.compactLabel == "preview • no-confidence")
        #expect(snapshot.detailLines.contains("error: paywall"))
        #expect(snapshot.detailLines.contains("content: full=false blocks=false"))
        #expect(snapshot.detailLines.contains("metrics: unavailable"))
        #expect(snapshot.detailLines.contains("reasons: unavailable"))
    }
}
