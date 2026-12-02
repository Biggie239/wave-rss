import XCTest
@testable import Wave

@MainActor
final class MozillaReadabilityWaveCleanupBenchmarkTests: XCTestCase {

    func testMozillaReadabilityWithWaveCleanupBenchmarkCorpus() throws {
        let extractor = try MozillaReadabilityWaveCleanupBenchmarkExtractor()
        let evaluations = try ArticleExtractionBenchmarkCorpus.cases.map { benchmarkCase in
            let result = try extractor.extract(from: benchmarkCase.html)
            return ArticleExtractionBenchmarkScorer.evaluate(result, against: benchmarkCase)
        }

        let total = ArticleExtractionBenchmarkScorer.totalScore(evaluations)
        XCTAssertGreaterThan(total.score, 0)
    }

    func testMozillaReadabilityWithWaveCleanupComparisonAgainstWaveBaseline() throws {
        let hybridExtractor = try MozillaReadabilityWaveCleanupBenchmarkExtractor()
        let waveExtractor = ArticleExtractor()

        let hybridEvaluations = try ArticleExtractionBenchmarkCorpus.cases.map { benchmarkCase in
            let result = try hybridExtractor.extract(from: benchmarkCase.html)
            return ArticleExtractionBenchmarkScorer.evaluate(result, against: benchmarkCase)
        }

        let waveEvaluations = ArticleExtractionBenchmarkCorpus.cases.map { benchmarkCase in
            let result = waveExtractor.extractBestResult(from: benchmarkCase.html)
            return ArticleExtractionBenchmarkScorer.evaluate(
                ArticleExtractionBenchmarkResult(
                    textContent: result.content,
                    contentHTML: result.contentHTML,
                    errorDescription: result.error == .none ? nil : String(describing: result.error)
                ),
                against: benchmarkCase
            )
        }

        let hybridTotal = ArticleExtractionBenchmarkScorer.totalScore(hybridEvaluations)
        let waveTotal = ArticleExtractionBenchmarkScorer.totalScore(waveEvaluations)

        XCTAssertGreaterThan(hybridTotal.score, 0)
        XCTAssertGreaterThan(waveTotal.score, 0)
    }
}
