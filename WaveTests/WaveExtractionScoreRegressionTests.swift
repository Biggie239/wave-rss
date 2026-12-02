import XCTest
@testable import Wave

/// Phase 6 score-never-goes-down gate. Runs every Real-Feed fixture
/// through `ArticleExtractor.extractBestResult`, scores each via the
/// existing `ArticleExtractionBenchmarkScorer`, and asserts both the
/// aggregate and every per-fixture score is ≥ the snapshot stored in
/// `WaveTests/scores-history.json`.
///
/// On the very first run (no snapshot yet) the test seeds the file
/// with the current measurements and passes — the resulting commit is
/// the baseline. From then on every PR that lands an extractor change
/// has to maintain or improve the existing quality, otherwise this test
/// fails with a per-fixture regression report.
///
/// Intentional improvements to the baseline:
/// run the test once with `WAVE_UPDATE_SCORE_BASELINE=1` to overwrite
/// the snapshot, review the diff, and commit the new file.
@MainActor
final class WaveExtractionScoreRegressionTests: XCTestCase {

    private var snapshotURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("scores-history.json")
    }

    func testScoreDoesNotRegressFromBaseline() throws {
        try XCTSkipIf(RealFeedFixtures.isPublicExport, "Real-feed fixtures are not part of the public export.")
        let cases = try RealFeedBenchmarkCorpus.loadCases()
        XCTAssertFalse(cases.isEmpty, "RealFeedBenchmarkCorpus has no fixtures")

        let extractor = ArticleExtractor()
        let evaluations = cases.map { benchmarkCase -> ArticleExtractionBenchmarkEvaluation in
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

        let current = ScoreHistoryTracker.snapshot(from: evaluations)
        let tracker = ScoreHistoryTracker(snapshotURL: snapshotURL)

        // Manual baseline-update mode — overwrite snapshot, log result,
        // pass without asserting. Used after intentional improvements
        // (see file-level docs).
        let updateMode = ProcessInfo.processInfo.environment[ScoreHistoryTracker.updateEnvKey] == "1"
        if updateMode {
            try tracker.write(current)
            print("[ScoreRegression] Updated baseline snapshot to \(current.totalScore)/\(current.maxScore) (\(current.fixtures.count) fixtures) at \(snapshotURL.path)")
            return
        }

        guard let baseline = try tracker.load() else {
            // First run for this fixture corpus — seed the baseline so
            // subsequent runs have something to assert against.
            try tracker.write(current)
            print("[ScoreRegression] Seeded baseline snapshot at \(snapshotURL.path) (\(current.totalScore)/\(current.maxScore))")
            return
        }

        let regressions = ScoreHistoryTracker.regressions(current: current, baseline: baseline)
        XCTAssertTrue(
            regressions.isEmpty,
            """
            Wave extraction score regressed from baseline (\(baseline.totalScore)/\(baseline.maxScore)) → current (\(current.totalScore)/\(current.maxScore)). To accept new lower scores intentionally, re-run with WAVE_UPDATE_SCORE_BASELINE=1 and commit the updated snapshot.

            Per-fixture regressions:
            \(regressions.joined(separator: "\n"))
            """
        )

        // Informational: log when scores improved but baseline wasn't
        // updated — the maintainer can decide whether to lock in the gain.
        if current.totalScore > baseline.totalScore {
            print("[ScoreRegression] Score improved from \(baseline.totalScore) to \(current.totalScore). Re-run with WAVE_UPDATE_SCORE_BASELINE=1 to lock in the new baseline.")
        }
    }
}
