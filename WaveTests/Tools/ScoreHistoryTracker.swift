import Foundation
@testable import Wave

/// Persistent score baseline reader/writer for the Phase 6
/// regression-gate tests. Stores per-fixture + aggregate scores in
/// `WaveTests/scores-history.json` so every PR has to maintain or
/// improve the existing extraction quality (Matter-style "score never
/// goes down" pattern).
struct ScoreHistoryTracker {

    /// Single fixture's snapshot — name + score + max so renames or
    /// max-score changes (a fixture acquires an `expectedImageCount`
    /// later and gains a category) are caught explicitly.
    struct FixtureRecord: Codable, Equatable {
        let name: String
        let score: Int
        let max: Int
    }

    /// File-wide snapshot. Writing always replaces the prior version;
    /// the JSON itself is committed so the baseline lives in git
    /// history alongside the production code that produced it.
    struct Snapshot: Codable, Equatable {
        let version: Int
        let totalScore: Int
        let maxScore: Int
        let fixtures: [FixtureRecord]
    }

    static let currentVersion = 1

    /// Override key — set to "1" to overwrite the on-disk snapshot
    /// instead of asserting against it. Used after intentional
    /// improvements (e.g. an extractor change that lifts the worst
    /// fixture from 1/2 to 2/2) to lock the new baseline in.
    static let updateEnvKey = "WAVE_UPDATE_SCORE_BASELINE"

    let snapshotURL: URL

    init(snapshotURL: URL) {
        self.snapshotURL = snapshotURL
    }

    // MARK: - I/O

    func load() throws -> Snapshot? {
        guard FileManager.default.fileExists(atPath: snapshotURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: snapshotURL)
        return try JSONDecoder().decode(Snapshot.self, from: data)
    }

    func write(_ snapshot: Snapshot) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(snapshot)
        try data.write(to: snapshotURL, options: .atomic)
    }

    // MARK: - Snapshot construction

    static func snapshot(
        from evaluations: [ArticleExtractionBenchmarkEvaluation]
    ) -> Snapshot {
        let total = ArticleExtractionBenchmarkScorer.totalScore(evaluations)
        let fixtures = evaluations.map {
            FixtureRecord(name: $0.name, score: $0.score, max: $0.maxScore)
        }
        return Snapshot(
            version: currentVersion,
            totalScore: total.score,
            maxScore: total.max,
            fixtures: fixtures
        )
    }

    // MARK: - Comparison

    /// Returns the list of regressions vs the baseline. Empty array
    /// means the current run met or exceeded every per-fixture score
    /// AND the global aggregate.
    static func regressions(
        current: Snapshot,
        baseline: Snapshot
    ) -> [String] {
        var regressions: [String] = []

        if current.totalScore < baseline.totalScore {
            regressions.append(
                "aggregate dropped \(baseline.totalScore) → \(current.totalScore) (out of \(baseline.maxScore))"
            )
        }

        let baselineByName = Dictionary(uniqueKeysWithValues: baseline.fixtures.map { ($0.name, $0) })
        for fixture in current.fixtures {
            guard let baselineFixture = baselineByName[fixture.name] else {
                // New fixture appeared in the corpus — informational,
                // not a regression. The aggregate gate covers any
                // overall drop introduced by the addition.
                continue
            }
            if fixture.score < baselineFixture.score {
                regressions.append(
                    "\(fixture.name) dropped \(baselineFixture.score) → \(fixture.score) (out of \(fixture.max))"
                )
            }
        }

        return regressions
    }
}
