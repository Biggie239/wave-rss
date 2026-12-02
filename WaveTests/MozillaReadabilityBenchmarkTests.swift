import XCTest
@testable import Wave

@MainActor
final class MozillaReadabilityBenchmarkTests: XCTestCase {

    func testMozillaReadabilityBenchmarkCorpus() throws {
        let extractor = try MozillaReadabilityBenchmarkExtractor()
        let evaluations = try ArticleExtractionBenchmarkCorpus.cases.map { benchmarkCase in
            let result = try extractor.extract(from: benchmarkCase.html)
            return ArticleExtractionBenchmarkScorer.evaluate(result, against: benchmarkCase)
        }

        let total = ArticleExtractionBenchmarkScorer.totalScore(evaluations)
        print("Mozilla benchmark total: \(total.score)/\(total.max)")
        for evaluation in evaluations {
            print("Mozilla \(evaluation.name): \(evaluation.score)/\(evaluation.maxScore) \(evaluation.failures)")
        }

        XCTAssertGreaterThan(total.score, 0)
    }

    func testMozillaReadabilityComparisonAgainstWaveBaseline() throws {
        let mozillaExtractor = try MozillaReadabilityBenchmarkExtractor()
        let waveExtractor = ArticleExtractor()

        let mozillaEvaluations = try ArticleExtractionBenchmarkCorpus.cases.map { benchmarkCase in
            let result = try mozillaExtractor.extract(from: benchmarkCase.html)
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

        let mozillaTotal = ArticleExtractionBenchmarkScorer.totalScore(mozillaEvaluations)
        let waveTotal = ArticleExtractionBenchmarkScorer.totalScore(waveEvaluations)

        print("Raw benchmark comparison Mozilla vs Wave: \(mozillaTotal.score)/\(mozillaTotal.max) vs \(waveTotal.score)/\(waveTotal.max)")
        XCTAssertGreaterThan(mozillaTotal.score, 0)
        XCTAssertGreaterThan(waveTotal.score, 0)
    }
}
