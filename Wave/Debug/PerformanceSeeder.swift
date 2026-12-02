#if DEBUG
import Foundation
import SwiftData

/// DEBUG-only synthetic-corpus seeder for the 2026-05 performance audit.
/// Idempotent via a `UserDefaults` key — the marker deliberately lives outside
/// SwiftData so it never appears in the app's `@Query [RSSFeed]` collections,
/// the Home visibility filter, or `FeedRefreshService.refreshAllFeedsWithResult`.
/// Activated by launch-arg `WAVE_PERF_SEED`. Never compiled into Release.
///
/// Caveat for the operator: the 30 seeded feeds carry `perf-seed://feed/N`
/// URLs that don't resolve over the network. Triggering "refresh all" during
/// a WAVE_PERF_SEED session will therefore report every seeded feed as a
/// failed refresh — expected, not a bug. Don't include the refresh-all
/// scenario in measurements taken against a seeded corpus unless you have
/// stubbed `URLSession` upstream.
/// What a `WAVE_PERF_SEED` launch actually found in the store. The baseline
/// script reads this and refuses to measure anything but the plain corpus.
nonisolated struct PerformanceSeedStatus: Codable, Equatable {
    var writtenAt: Date
    var syncEnabled: Bool
    var seededFeeds: Int
    var seededArticles: Int
    var totalFeeds: Int
    var totalArticles: Int

    static let fileName = "perf-seed-status.json"
}

@MainActor
final class PerformanceSeeder {
    private let modelContext: ModelContext
    private static let markerDefaultsKey = "WaveDebug.PerformanceSeeder.didSeed"

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    nonisolated deinit { }

    func currentStatus(defaults: UserDefaults = .standard) throws -> PerformanceSeedStatus {
        let seedFeeds = #Predicate<RSSFeed> { $0.title.starts(with: "Seed Feed ") }
        let seedArticles = #Predicate<Article> { $0.guid.starts(with: "perf-seed-") }
        return PerformanceSeedStatus(
            writtenAt: Date(),
            syncEnabled: defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync),
            seededFeeds: try modelContext.fetchCount(FetchDescriptor(predicate: seedFeeds)),
            seededArticles: try modelContext.fetchCount(FetchDescriptor(predicate: seedArticles)),
            totalFeeds: try modelContext.fetchCount(FetchDescriptor<RSSFeed>()),
            totalArticles: try modelContext.fetchCount(FetchDescriptor<Article>())
        )
    }

    /// Writes `currentStatus` to Caches, where `scripts/perf-baseline.sh` picks it up.
    func writeStatusReport() {
        do {
            let directory = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let data = try JSONEncoder().encode(try currentStatus())
            try data.write(to: directory.appending(path: PerformanceSeedStatus.fileName), options: .atomic)
        } catch {
            print("[PerformanceSeeder] status report failed: \(error)")
        }
    }

    /// Seeds `feedCount` synthetic feeds with `articlesPerFeed` articles each.
    /// No-op on the second call thanks to the `UserDefaults` marker.
    /// Every other feed has `showInHome == false` so the Home visibility loop has
    /// realistic skip work to do, and every 5th article carries a ~100 KB
    /// `fullContent` payload so Search hotspot (Finding 4) is observable in
    /// profiles.
    func seedIfNeeded(
        feedCount: Int = 30,
        articlesPerFeed: Int = 200,
        defaults: UserDefaults = .standard
    ) {
        // Hard refusal: ModelContainerFactory puts `RSSFeed` in the
        // CloudKit-backed configuration (`cloudKitDatabase: .automatic`)
        // when iCloud sync is enabled. Seeding 30 synthetic feeds into
        // that container would propagate the perf-seed:// subscriptions
        // to the developer's real Apple-linked iCloud account and
        // mirror them to their other devices. Refuse and log so the
        // operator knows to disable sync before profiling.
        if defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) {
            print("[PerformanceSeeder] iCloud sync is enabled — refusing to seed into CloudKit-backed container. Disable iCloud sync (Settings → Konto) and relaunch with WAVE_PERF_SEED to populate a local-only profiling corpus.")
            return
        }

        if defaults.bool(forKey: Self.markerDefaultsKey) { return }

        // Defense-in-depth: if seeded feeds somehow remain while the
        // UserDefaults marker is gone (partial wipe / older builds),
        // the next WAVE_PERF_SEED launch must not insert another full
        // synthetic corpus on top. Cheap: indexed lookup of one
        // sentinel feed.
        let sentinelURL = URL(string: "perf-seed://feed/0")!
        let sentinelDescriptor = FetchDescriptor<RSSFeed>(
            predicate: #Predicate<RSSFeed> { $0.url == sentinelURL }
        )
        if let existing = try? modelContext.fetchCount(sentinelDescriptor), existing > 0 {
            // Seeded feeds present but marker missing — resync marker
            // and skip. Subsequent launches go through the fast path.
            defaults.set(true, forKey: Self.markerDefaultsKey)
            return
        }

        let now = Date()
        for feedIndex in 0..<feedCount {
            let feed = RSSFeed(
                title: "Seed Feed \(feedIndex)",
                url: URL(string: "perf-seed://feed/\(feedIndex)")!
            )
            feed.showInHome = (feedIndex % 2 == 0)
            modelContext.insert(feed)

            for articleIndex in 0..<articlesPerFeed {
                let articleURL = URL(string: "perf-seed://article/\(feedIndex)/\(articleIndex)")!
                let article = Article(
                    guid: "perf-seed-\(feedIndex)-\(articleIndex)",
                    title: "Seed feed \(feedIndex) article \(articleIndex)",
                    publishedAt: now.addingTimeInterval(-Double(articleIndex * 60)),
                    url: articleURL,
                    summary: "Lorem ipsum dolor sit amet seed summary \(articleIndex).",
                    feedID: feed.id
                )
                if articleIndex % 5 == 0 {
                    article.fullContent = String(repeating: "x", count: 100_000)
                }
                article.isRead = (articleIndex % 3 == 0)
                modelContext.insert(article)
            }
            let unread = (0..<articlesPerFeed).filter { $0 % 3 != 0 }.count
            FeedLocalUnread.set(unread, for: feed.id, in: modelContext)
        }

        // Set the idempotency marker ONLY after a confirmed successful
        // save. If persistence fails mid-seed (store write error, invalid
        // pending object) we want the next launch with WAVE_PERF_SEED to
        // retry rather than silently no-op on top of a half-materialised
        // corpus.
        do {
            try modelContext.save()
            defaults.set(true, forKey: Self.markerDefaultsKey)
        } catch {
            print("[PerformanceSeeder] save failed, marker NOT set — will retry on next launch: \(error)")
        }
    }

    /// Adds what the list scenarios need to a seeded corpus: a folder with
    /// half of the feeds and 600 favourites. Separate from `seedIfNeeded` so
    /// a device that is already seeded gets it without being wiped. The
    /// corpus itself stays unchanged, so `currentStatus` still reads 30/6000.
    func seedListScenariosIfNeeded(defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) else { return }

        let folderName = Self.folderName
        let existingFolders = FetchDescriptor<Folder>(predicate: #Predicate { $0.name == folderName })
        guard (try? modelContext.fetchCount(existingFolders)) == 0 else { return }

        let seedFeeds = #Predicate<RSSFeed> { $0.title.starts(with: "Seed Feed ") }
        guard let feeds = try? modelContext.fetch(FetchDescriptor(predicate: seedFeeds, sortBy: [SortDescriptor(\.title)])),
              feeds.count == 30 else { return }

        let folder = Folder(name: folderName)
        modelContext.insert(folder)
        for feed in feeds.prefix(15) {
            feed.folder = folder
        }

        // Index 1, not 0: the reader scenarios use the articles at index 0.
        let favourites = (0..<30).flatMap { feed in
            stride(from: 1, to: 200, by: 10).map { "perf-seed-\(feed)-\($0)" }
        }
        let favouritesFetch = FetchDescriptor<Article>(predicate: #Predicate { favourites.contains($0.guid) })
        do {
            for article in try modelContext.fetch(favouritesFetch) {
                article.isStarred = true
            }
            try modelContext.save()
        } catch {
            modelContext.rollback()
            print("[PerformanceSeeder] list scenarios failed, will retry on next launch: \(error)")
        }
    }

    private static let folderName = "Seed Folder"
}
#endif
