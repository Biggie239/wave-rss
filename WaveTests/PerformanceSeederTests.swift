#if DEBUG
import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct PerformanceSeederTests {


    private func makeContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self])
        let configuration = ModelConfiguration(
            "Tests-PerfSeeder-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let container = try ModelContainer(for: schema, configurations: [configuration])
        return ModelContext(container)
    }

    /// Per-test UserDefaults suite so the marker key doesn't leak between
    /// runs or pollute the host `.standard` defaults. Clears the *actual*
    /// UUID-suffixed suite name before returning (previous version cleared
    /// a fixed "PerfSeederTests" domain that never existed → defaults leak).
    private func makeDefaults() -> UserDefaults {
        let suiteName = "PerfSeederTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }

    /// Pin: after `seedIfNeeded` the corpus is exactly 30 feeds + 30*200 articles.
    /// Marker lives in UserDefaults, not as an RSSFeed, so the feed count is
    /// the real seeded count — no marker-feed contamination of @Query collections.
    @Test func seedsExpectedCorpus() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        let seeder = PerformanceSeeder(modelContext: context)

        seeder.seedIfNeeded(defaults: defaults)

        let feeds = try context.fetch(FetchDescriptor<RSSFeed>())
        #expect(feeds.count == 30)

        let articles = try context.fetch(FetchDescriptor<Article>())
        #expect(articles.count == 30 * 200)
    }

    /// Pin: the list scenarios add a folder and favourites, leave the corpus
    /// counts alone and run only once.
    @Test func listScenariosAddFolderAndFavouritesOnce() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        let seeder = PerformanceSeeder(modelContext: context)
        seeder.seedIfNeeded(defaults: defaults)

        seeder.seedListScenariosIfNeeded(defaults: defaults)
        seeder.seedListScenariosIfNeeded(defaults: defaults)

        let folders = try context.fetch(FetchDescriptor<Folder>())
        #expect(folders.count == 1)
        let feeds = try context.fetch(FetchDescriptor<RSSFeed>())
        #expect(feeds.count == 30)
        #expect(feeds.filter { $0.folder != nil }.count == 15)
        let favourites = FetchDescriptor<Article>(predicate: #Predicate { $0.isStarred })
        #expect(try context.fetchCount(favourites) == 600)
        #expect(try context.fetchCount(FetchDescriptor<Article>()) == 6000)
    }

    /// Pin: no folder may reach an iCloud-backed container.
    @Test func listScenariosRefuseWithSyncOn() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        let seeder = PerformanceSeeder(modelContext: context)
        seeder.seedIfNeeded(defaults: defaults)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        seeder.seedListScenariosIfNeeded(defaults: defaults)

        #expect(try context.fetchCount(FetchDescriptor<Folder>()) == 0)
    }

    /// Pin: idempotency via the UserDefaults marker — second call is a no-op.
    @Test func secondCallIsNoOp() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        let seeder = PerformanceSeeder(modelContext: context)

        seeder.seedIfNeeded(defaults: defaults)
        let firstFeedCount = try context.fetch(FetchDescriptor<RSSFeed>()).count
        let firstArticleCount = try context.fetch(FetchDescriptor<Article>()).count

        seeder.seedIfNeeded(defaults: defaults)
        let secondFeedCount = try context.fetch(FetchDescriptor<RSSFeed>()).count
        let secondArticleCount = try context.fetch(FetchDescriptor<Article>()).count

        #expect(firstFeedCount == secondFeedCount)
        #expect(firstArticleCount == secondArticleCount)
    }

    /// Pin: if seeded feeds already exist in the store but the
    /// UserDefaults marker is gone (e.g. after an incomplete wipe),
    /// `seedIfNeeded` must NOT re-insert another full corpus on top.
    /// It should re-sync the marker and skip.
    @Test func skipsSeedingWhenSeededFeedsExistButMarkerCleared() throws {
        let context = try makeContext()
        let defaults = makeDefaults()

        // First seed lays down the corpus and sets the marker.
        PerformanceSeeder(modelContext: context).seedIfNeeded(defaults: defaults)
        let firstFeedCount = try context.fetch(FetchDescriptor<RSSFeed>()).count
        #expect(firstFeedCount == 30)

        // Simulate a cleared marker while the corpus still exists.
        defaults.removeObject(forKey: "WaveDebug.PerformanceSeeder.didSeed")
        #expect(defaults.bool(forKey: "WaveDebug.PerformanceSeeder.didSeed") == false)

        // Second seed must detect the existing corpus and bail —
        // NOT double the feed count.
        PerformanceSeeder(modelContext: context).seedIfNeeded(defaults: defaults)
        let secondFeedCount = try context.fetch(FetchDescriptor<RSSFeed>()).count
        #expect(secondFeedCount == 30)

        // And the marker must be resynced so subsequent launches take
        // the fast path.
        #expect(defaults.bool(forKey: "WaveDebug.PerformanceSeeder.didSeed"))
    }

    /// Pin: when iCloud sync is enabled, the seeder refuses to run —
    /// would otherwise propagate perf-seed:// feeds to the developer's
    /// real iCloud account via the CloudKit-backed RSSFeed configuration.
    @Test func refusesToSeedWhenICloudSyncEnabled() throws {
        let context = try makeContext()
        let defaults = makeDefaults()

        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        PerformanceSeeder(modelContext: context).seedIfNeeded(defaults: defaults)

        // Nothing seeded — store is empty.
        let feedCount = try context.fetchCount(FetchDescriptor<RSSFeed>())
        #expect(feedCount == 0)

        // Marker NOT set — so the seeder will retry once sync is off.
        #expect(defaults.bool(forKey: "WaveDebug.PerformanceSeeder.didSeed") == false)
    }

    /// Pin: marker key in defaults survives the seed call so subsequent
    /// PerformanceSeeder instances honour the no-op gate too.
    @Test func statusSeparatesTheCorpusFromOtherData() throws {
        let context = try makeContext()
        let defaults = makeDefaults()
        let seeder = PerformanceSeeder(modelContext: context)
        seeder.seedIfNeeded(defaults: defaults)

        context.insert(RSSFeed(title: "Personal", url: URL(string: "https://example.com/feed")!))
        try context.save()

        let status = try seeder.currentStatus(defaults: defaults)

        #expect(status.seededFeeds == 30)
        #expect(status.seededArticles == 6_000)
        #expect(status.totalFeeds == 31)
        #expect(status.totalArticles == 6_000)
        #expect(status.syncEnabled == false)
    }

    @Test func markerPersistsAcrossSeederInstances() throws {
        let context = try makeContext()
        let defaults = makeDefaults()

        PerformanceSeeder(modelContext: context).seedIfNeeded(defaults: defaults)
        let firstFeedCount = try context.fetch(FetchDescriptor<RSSFeed>()).count

        // Fresh seeder instance, same defaults — second seed must be a no-op.
        PerformanceSeeder(modelContext: context).seedIfNeeded(defaults: defaults)
        let secondFeedCount = try context.fetch(FetchDescriptor<RSSFeed>()).count

        #expect(firstFeedCount == 30)
        #expect(secondFeedCount == firstFeedCount)
    }
}
#endif
