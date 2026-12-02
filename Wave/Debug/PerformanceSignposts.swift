import os
import os.lock
import os.signpost

/// Shared signposter for Wave performance-audit hotspots.
/// Always compiled in — signposts have no cost without a profiler attached.
///
/// # Profiling protocol (2026-09 broad audit)
///
/// All intervals/events use `PerformanceSignpost.signposter`,
/// subsystem `wave.perf`, category `audit`. Instruments → **Points of Interest**
/// shows them under these exact names:
///
/// Legacy (2026-05):
///   - `HomeFeedByIDPage`   — `HomePagination.collectVisible(...)`
///   - `HomeUnreadCount`    — `HomeView.fetchTotalUnreadCount()`
///   - `RefreshFeedDedup`   — `FeedRefreshService.refreshFeed(_:)`
///   - `SearchFullContent`  — `SearchManager.search(query:filters:)`
///
/// Broad audit additions (2026-09):
///   - `ColdLaunch`         — `WaveApp.init` → first `HomeView.onAppear`
///   - `ReaderOpen`         — `ReaderView` appear → first readable body ready
///   - `ArticleExtract`     — `ArticleFullTextService.extractFullContent(for:)`
///   - `ReaderScrollPage`   — event every ~10% reading-progress bucket (not per frame)
///
/// # Baseline device
///
/// Prefer a physical ProMotion device (e.g. iPhone Air, 120 Hz) for Animation
/// Hitches. Simulator numbers remain comparative only. Full operator checklist:
/// interne Unterlagen (nicht veröffentlicht).
///
/// # Scenarios
///
/// ## A — Seeded corpus (`WAVE_PERF_SEED`, iCloud sync OFF)
///
/// Launch with `WAVE_PERF_SEED` to materialize 30 feeds × 200 articles (half
/// `showInHome`, every 5th article ~100 KB `fullContent`). Then:
///
///   1. **Cold launch** — kill app, relaunch → one `ColdLaunch` interval.
///   2. **Home page-load** — open Home, scroll past 5 pages → `HomeFeedByIDPage`
///      per page + `HomeUnreadCount` on appear.
///   3. **Reader open + scroll** — open a long article → `ReaderOpen`, then
///      scroll → sparse `ReaderScrollPage` events; use Animation Hitches in parallel.
///   4. **Extraction** — open an article without `fullContent` (or force extract)
///      → `ArticleExtract` (+ nested work inside `ReaderOpen` if auto-extract).
///   5. **Full-content search** — type a 4-char query → `SearchFullContent`.
///
/// ## B — Real feeds (Refresh / Sync)
///
/// **Not runnable against the seeded corpus.** Seeded feeds carry
/// `perf-seed://feed/N` URLs that `URLSession` cannot resolve — refresh
/// paths fail before reaching the dedup phase the `RefreshFeedDedup`
/// signpost wraps. To profile `RefreshFeedDedup`:
///   - **Real-feed run** (recommended): disable iCloud sync (or accept sync
///     cost separately), add ~20–30 real RSS feeds, trigger "Alle aktualisieren".
///   - **URLSession stub upstream**: inject a stub `URLProtocol` for
///     `perf-seed://`. Not implemented; track separately if needed.
///
/// Never enable iCloud sync while seeding — `PerformanceSeeder` hard-refuses.
enum PerformanceSignpost {
    nonisolated static let signposter = OSSignposter(
        logger: Logger(subsystem: "wave.perf", category: "audit")
    )

    /// Holds the in-flight `ColdLaunch` interval so the first Home appear can end it.
    private nonisolated static let coldLaunchState = OSAllocatedUnfairLock<OSSignpostIntervalState?>(initialState: nil)

    /// Begin once per process from `WaveApp.init` (skipped under unit tests).
    nonisolated static func beginColdLaunch() {
        coldLaunchState.withLock { existing in
            guard existing == nil else { return }
            let id = signposter.makeSignpostID()
            existing = signposter.beginInterval("ColdLaunch", id: id)
        }
    }

    /// End on first `HomeView` appear; later calls are no-ops.
    nonisolated static func endColdLaunchIfNeeded() {
        coldLaunchState.withLock { existing in
            guard let state = existing else { return }
            signposter.endInterval("ColdLaunch", state)
            existing = nil
        }
    }

    /// Discrete scroll marker (~10% buckets). Safe to call from preference updates.
    nonisolated static func emitReaderScrollBucket(_ bucket: Int) {
        signposter.emitEvent("ReaderScrollPage", "bucket:\(bucket)")
    }
}
