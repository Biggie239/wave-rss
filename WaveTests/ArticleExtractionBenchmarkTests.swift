import XCTest
@testable import Wave

@MainActor
final class ArticleExtractionBenchmarkTests: XCTestCase {

    func testWaveBaselineBenchmarkCorpus() {
        let extractor = ArticleExtractor()
        let evaluations = ArticleExtractionBenchmarkCorpus.cases.map { benchmarkCase in
            let result = extractor.extractBestResult(from: benchmarkCase.html)
            return ArticleExtractionBenchmarkScorer.evaluate(
                ArticleExtractionBenchmarkResult(
                    textContent: result.content,
                    contentHTML: result.contentHTML,
                    errorDescription: result.error == .none ? nil : String(describing: result.error)
                ),
                against: benchmarkCase
            )
        }

        let total = ArticleExtractionBenchmarkScorer.totalScore(evaluations)
        print("Wave benchmark total: \(total.score)/\(total.max)")
        for evaluation in evaluations {
            print("Wave \(evaluation.name): \(evaluation.score)/\(evaluation.maxScore) \(evaluation.failures)")
        }

        XCTAssertGreaterThan(total.score, 0)
    }
}
