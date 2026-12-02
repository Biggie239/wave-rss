import Testing
import Foundation
@testable import Wave

@MainActor
@Suite(.enabled(if: RealFeedFixtures.areAvailable, RealFeedFixtures.skipReason))
struct RealFeedExtractionReplayTests {
    private let validator = ContentQualityValidator()

    @Test func waveRealFeedReplayCorpus() throws {
        let benchmarkCases = try RealFeedBenchmarkCorpus.loadCases()
        let extractor = ArticleExtractor()

        let evaluations = benchmarkCases.map { benchmarkCase in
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

        assertNonEmptyBenchmark(evaluations, label: "Wave real-feed")
    }

    @Test func mozillaRealFeedReplayCorpus() throws {
        let benchmarkCases = try RealFeedBenchmarkCorpus.loadCases()
        let extractor = try MozillaReadabilityBenchmarkExtractor()

        let evaluations = benchmarkCases.map { benchmarkCase in
            let result = safeMozillaResult(for: benchmarkCase, extractor: extractor)
            return ArticleExtractionBenchmarkScorer.evaluate(result, against: benchmarkCase)
        }

        assertNonEmptyBenchmark(evaluations, label: "Mozilla real-feed")
    }

    @Test func mozillaWaveCleanupRealFeedReplayCorpus() throws {
        let benchmarkCases = try RealFeedBenchmarkCorpus.loadCases()
        let extractor = try MozillaReadabilityWaveCleanupBenchmarkExtractor()

        let evaluations = benchmarkCases.map { benchmarkCase in
            let result = safeMozillaWaveCleanupResult(for: benchmarkCase, extractor: extractor)
            return ArticleExtractionBenchmarkScorer.evaluate(result, against: benchmarkCase)
        }

        assertNonEmptyBenchmark(evaluations, label: "Mozilla+Wave real-feed")
    }

    @Test func waveRealFeedReplayChoosesExpectedContentModes() throws {
        let extractor = ArticleExtractor()

        for fixture in try RealFeedBenchmarkCorpus.loadFixtures() {
            guard let expectedMode = fixture.expectedContentMode else { continue }

            let html = try RealFeedBenchmarkCorpus.html(for: fixture.fixtureFileName)
            let result = extractor.extractBestResult(from: html)
            let report = result.contentBlocks.isEmpty
                ? nil
                : validator.evaluateStructuredContent(blocks: result.contentBlocks, fullText: result.content)

            let mode = ReaderContentPresentationPolicy.contentMode(
                hasFullContent: !result.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                hasStructuredBlocks: !result.contentBlocks.isEmpty,
                extractionError: result.error,
                confidenceReport: report
            )

            #expect(mode == expectedMode)
        }
    }

    private func assertNonEmptyBenchmark(
        _ evaluations: [ArticleExtractionBenchmarkEvaluation],
        label: String
    ) {
        let total = ArticleExtractionBenchmarkScorer.totalScore(evaluations)
        var summaryLines = ["\(label) benchmark total: \(total.score)/\(total.max)"]
        for evaluation in evaluations {
            summaryLines.append("\(label) \(evaluation.name): \(evaluation.score)/\(evaluation.maxScore) \(evaluation.failures)")
        }
        let summary = summaryLines.joined(separator: "\n")
        print(summary)
        writeSummary(summary, label: label)
        Attachment.record(summary, named: "\(label)-summary")

        #expect(total.score > 0)
    }

    private func writeSummary(_ summary: String, label: String) {
        let sanitizedLabel = label
            .lowercased()
            .replacingOccurrences(of: "+", with: "-plus-")
            .replacingOccurrences(of: " ", with: "-")
        let outputURL = URL(fileURLWithPath: "/tmp/wave-real-feed-\(sanitizedLabel).txt")

        do {
            try summary.write(to: outputURL, atomically: true, encoding: .utf8)
        } catch {
            Issue.record("Failed to write benchmark summary for \(label): \(error)")
        }
    }

    private func safeMozillaResult(
        for benchmarkCase: ArticleExtractionBenchmarkCase,
        extractor: MozillaReadabilityBenchmarkExtractor
    ) -> ArticleExtractionBenchmarkResult {
        do {
            return try extractor.extract(from: benchmarkCase.html)
        } catch {
            return ArticleExtractionBenchmarkResult(
                textContent: "",
                contentHTML: nil,
                errorDescription: String(describing: error)
            )
        }
    }

    private func safeMozillaWaveCleanupResult(
        for benchmarkCase: ArticleExtractionBenchmarkCase,
        extractor: MozillaReadabilityWaveCleanupBenchmarkExtractor
    ) -> ArticleExtractionBenchmarkResult {
        do {
            return try extractor.extract(from: benchmarkCase.html)
        } catch {
            return ArticleExtractionBenchmarkResult(
                textContent: "",
                contentHTML: nil,
                errorDescription: String(describing: error)
            )
        }
    }
}
