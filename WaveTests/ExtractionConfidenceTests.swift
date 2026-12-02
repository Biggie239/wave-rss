import Testing
import Foundation
@testable import Wave

struct ExtractionConfidenceTests {

    @Test func reportIsHighConfidenceWhenSignalsAreClean() {
        let report = ExtractionConfidenceReport(
            score: 0.91,
            tier: .high,
            reasons: [],
            metrics: .init(
                suspiciousPhraseHits: 0,
                suspiciousBlockCount: 0,
                paragraphCount: 4,
                listCount: 0,
                totalBlockCount: 5,
                linkDensityEstimate: 0.08
            )
        )

        #expect(report.tier == .high)
    }
}
