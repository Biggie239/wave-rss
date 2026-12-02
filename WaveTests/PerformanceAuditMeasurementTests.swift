import XCTest
import SwiftData
@testable import Wave

/// Headless "after"-value measurements for the 2026-05 performance audit.
///
/// The four perf fixes (PRs #17–#20) shipped to `main`, but the before/after
/// numbers from the PR bodies were never measured — no cloud CI, no Instruments
/// run during implementation. This suite captures the **"after" medians** for
/// the three corpus-drivable hotspots so the claimed wins are at least
/// quantified on the simulator. Design notes: interne Unterlagen (nicht
/// veröffentlicht).
///
/// Scope ("Weg eins"): after-values only, no pre-fix baseline.
///
/// ## Intentionally omitted: RefreshFeedDedup (Finding 3)
///
/// Seeded feeds carry `perf-seed://` URLs that `URLSession` cannot resolve, so
/// the refresh path fails before reaching the dedup phase the `RefreshFeedDedup`
/// signpost wraps (see `PerformanceSignposts.swift`). Profiling it needs real
/// feeds or a `URLProtocol` stub — out of scope here, tracked separately.
///
/// ## Caveats baked into every number
/// - Simulator **comparative** values, not absolute device timings.
/// - **After-only** — no before baseline.
/// - Scenarios 1 & 2 measure a faithful **reproduction** of the view's
///   computation (the private `HomeView` methods are not unit-callable).
@MainActor
final class PerformanceAuditMeasurementTests: XCTestCase {

    private var container: ModelContainer!
    private var context: ModelContext!
    private var defaultsSuite: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        try super.setUpWithError()
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        context = ModelContext(container)

        // Isolated defaults suite: `useICloudSync` is absent → false, so the
        // seeder's CloudKit hard-refusal does not trip, and the didSeed marker
        // starts clear so we get a full fresh corpus.
        suiteName = "perf-audit-\(UUID().uuidString)"
        defaultsSuite = UserDefaults(suiteName: suiteName)

        PerformanceSeeder(modelContext: context).seedIfNeeded(defaults: defaultsSuite)
    }

    override func tearDownWithError() throws {
        defaultsSuite.removePersistentDomain(forName: suiteName)
        defaultsSuite = nil
        suiteName = nil
        context = nil
        container = nil
        try super.tearDownWithError()
    }

    nonisolated deinit { }

    // MARK: - Timing helpers

    /// Median wall-clock of `body` over `iterations` runs after discarding
    /// `warmup` runs. Median (not mean) to stay robust against outliers.
    private func median(iterations: Int = 7, warmup: Int = 2, _ body: () -> Void) -> Duration {
        for _ in 0..<warmup { body() }
        var samples: [Duration] = []
        samples.reserveCapacity(iterations)
        for _ in 0..<iterations {
            samples.append(ContinuousClock().measure(body))
        }
        samples.sort()
        return samples[samples.count / 2]
    }

    /// Async overload for the `SearchManager.search` hotspot.
    private func median(iterations: Int = 7, warmup: Int = 2, _ body: () async -> Void) async -> Duration {
        for _ in 0..<warmup { await body() }
        var samples: [Duration] = []
        samples.reserveCapacity(iterations)
        for _ in 0..<iterations {
            let start = ContinuousClock.now
            await body()
            samples.append(ContinuousClock.now - start)
        }
        samples.sort()
        return samples[samples.count / 2]
    }

    private func milliseconds(_ d: Duration) -> Double {
        let (s, atto) = d.components
        return Double(s) * 1_000 + Double(atto) / 1_000_000_000_000_000
    }

    private func report(_ name: String, _ d: Duration) {
        let line = String(format: "[PERF-AUDIT] %@: median %.3f ms", name, milliseconds(d))
        print(line)
        // Opt-in file sink: stdout from the sim test process is not captured in
        // the xcodebuild log, so a profiling run can set WAVE_PERF_OUT to an
        // absolute host path (the simulator runs as a host process, so the path
        // is writable) and read the medians back. Normal test runs write nothing.
        guard let path = ProcessInfo.processInfo.environment["WAVE_PERF_OUT"],
              let data = (line + "\n").data(using: .utf8) else { return }
        let url = URL(fileURLWithPath: path)
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: url)
        }
    }

    // MARK: - Corpus smoke

    func testCorpusSeeded() throws {
        let feeds = try context.fetchCount(FetchDescriptor<RSSFeed>())
        let articles = try context.fetchCount(FetchDescriptor<Article>())
        XCTAssertEqual(feeds, 30, "seeder should materialise 30 feeds")
        XCTAssertEqual(articles, 6000, "seeder should materialise 30 × 200 articles")
    }

    // MARK: - Scenario 1: Home page-load (HomeFeedByIDPage)

    /// Reproduces `HomeView.fetchPage`'s use of `HomePagination.collectVisible`
    /// (Wave/Views/HomeView.swift:237-257): paged `Article` fetch + showInHome
    /// visibility predicate, swept across 5 pages.
    func testMeasureHomePageLoad() throws {
        let pageSize = 50
        let chunk = pageSize * 2
        let sort = [SortDescriptor<Article>(\.publishedAt, order: .reverse)]
        let feeds = try context.fetch(FetchDescriptor<RSSFeed>())
        let feedByIDSnapshot = Dictionary(uniqueKeysWithValues: feeds.map { ($0.id, $0) })

        let median = median {
            var globalOffset = 0
            for _ in 0..<5 {
                let result = HomePagination.collectVisible(
                    pageSize: pageSize,
                    fetchChunk: { localOffset in
                        var descriptor = FetchDescriptor<Article>(sortBy: sort)
                        descriptor.fetchLimit = chunk
                        descriptor.fetchOffset = globalOffset + localOffset
                        return (try? self.context.fetch(descriptor)) ?? []
                    },
                    isVisible: { article in
                        guard let feedID = article.feedID else { return true }
                        return feedByIDSnapshot[feedID]?.showInHome ?? false
                    }
                )
                globalOffset += result.rawConsumed
                if result.articles.isEmpty { break }
            }
        }

        report("HomeFeedByIDPage (5-page sweep)", median)
        XCTAssertGreaterThan(feeds.count, 0)
    }

    // MARK: - Scenario 2: Unread count (HomeUnreadCount)

    /// Reproduces `HomeView.fetchTotalUnreadCount`
    /// (Wave/Views/HomeView.swift:306-312): home-feed denormalised sum + a tight
    /// orphan-unread `fetchCount`.
    func testMeasureUnreadCount() throws {
        let feeds = try context.fetch(FetchDescriptor<RSSFeed>())
        let orphanDescriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { !$0.isRead && $0.feedID == nil }
        )

        var lastTotal = 0
        let median = median {
            let unreadCounts = FeedLocalUnread.countsByFeedID(
                (try? self.context.fetch(FetchDescriptor<FeedLocalState>())) ?? []
            )
            let homeFeedSum = HomeUnreadCountAggregator.homeFeedSum(
                feeds: feeds,
                unreadCounts: unreadCounts
            )
            let orphanCount = (try? self.context.fetchCount(orphanDescriptor)) ?? 0
            lastTotal = homeFeedSum + orphanCount
        }

        report("HomeUnreadCount", median)
        XCTAssertGreaterThanOrEqual(lastTotal, 0)
    }

    // MARK: - Scenario 3: Full-content search (SearchFullContent)

    /// Drives the real `SearchManager.search` over the seeded corpus with a
    /// query that exists **only** in `fullContent`.
    ///
    /// The seeder fills `fullContent` with repeated `"x"` (every 5th article,
    /// 1200 rows) while titles/summaries never contain `"x"`. Querying `"xxxx"`
    /// therefore forces the four-column `#Predicate` OR to evaluate the
    /// `fullContent` branch — a title/summary term (e.g. `"seed"`) would
    /// short-circuit the OR and the `SearchFullContent` number would never
    /// touch the full-content scan it claims to measure (Codex P2, PR #33).
    func testMeasureFullContentSearch() async throws {
        let manager = SearchManager(modelContext: context)
        var lastCount = 0
        let median = await median {
            let results = await manager.search(query: "xxxx")
            lastCount = results.count
        }

        report("SearchFullContent", median)
        // 1200 articles carry the "x" payload; search caps output at prefix(200).
        // A non-zero count is only reachable if the full-content branch ran.
        XCTAssertEqual(lastCount, 200, "query 'xxxx' matches only fullContent — proves the full-content path was scanned")
    }
}
