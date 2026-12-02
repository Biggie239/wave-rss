import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct DataResetManagerTests {

    private let container: ModelContainer

    init() throws {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
    }

    private final class FakeRuntime: AppContainerProviding {
        var modelContainer: ModelContainer
        var reloadError: Error?
        var reloadCount = 0

        init(container: ModelContainer) {
            self.modelContainer = container
        }

        func reloadForCurrentPolicy() throws {
            reloadCount += 1
            if let reloadError {
                throw reloadError
            }
        }
    }

    @Test func wipeAllContentRemovesFeedsFoldersArticlesAndUsers() throws {
        let context = ModelContext(container)

        let feed = RSSFeed(title: "Keep?", url: URL(string: "https://example.com/feed")!)
        context.insert(feed)
        context.insert(Folder(name: "News"))
        context.insert(Article(
            guid: "a1",
            title: "Hello",
            publishedAt: Date(),
            url: URL(string: "https://example.com/a")!,
            summary: nil,
            feedID: feed.id
        ))
        FeedLocalUnread.set(4, for: feed.id, in: context)
        context.insert(User(email: "guest@wave.local", displayName: "Reader", firebaseUID: nil))
        context.insert(ReadingProgress(articleID: UUID(), scrollPosition: 0.4))
        context.insert(ReadingProfile())
        context.insert(ReadingStats(date: Date()))
        context.insert(SyncedProfile(appleUserID: "apple.wipe"))
        try context.save()

        try DataResetManager.wipeAllContent(in: context)

        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<Folder>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<SyncedProfile>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<Article>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<FeedLocalState>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<User>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<ReadingProgress>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<ReadingProfile>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<ReadingStats>()).count == 0)
    }

    @Test func wipeLocalStoreEntitiesOnlyLeavesFeedsAndFoldersUntouched() throws {
        let context = ModelContext(container)
        let feed = RSSFeed(title: "Cloud feed", url: URL(string: "https://example.com/cloud")!)
        context.insert(feed)
        FeedLocalUnread.set(9, for: feed.id, in: context)
        context.insert(Folder(name: "Synced"))
        context.insert(Article(
            guid: "local-a",
            title: "Local article",
            publishedAt: Date(),
            url: URL(string: "https://example.com/local")!,
            feedID: feed.id
        ))
        context.insert(User(email: "guest@wave.local", displayName: "Reader", firebaseUID: nil))
        try context.save()

        try DataResetManager.wipeLocalStoreEntitiesOnly(in: context)

        let feeds = try context.fetch(FetchDescriptor<RSSFeed>())
        #expect(feeds.count == 1)
        #expect(try context.fetch(FetchDescriptor<FeedLocalState>()).isEmpty)
        #expect(try context.fetch(FetchDescriptor<Folder>()).count == 1)
        #expect(try context.fetch(FetchDescriptor<Article>()).count == 0)
        #expect(try context.fetch(FetchDescriptor<User>()).count == 0)
    }

    @Test func failedDetachLeavesFeedsUntouchedAndDefersWipe() throws {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerFailedDetach"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let context = ModelContext(container)
        let feed = RSSFeed(title: "Keep remote", url: URL(string: "https://example.com/keep")!)
        context.insert(feed)
        context.insert(Folder(name: "Keep"))
        context.insert(Article(
            guid: "a-fail",
            title: "Wipe me",
            publishedAt: Date(),
            url: URL(string: "https://example.com/wipe")!,
            feedID: feed.id
        ))
        try context.save()

        let runtime = FakeRuntime(container: container)
        runtime.reloadError = NSError(domain: "DataResetManagerTests", code: 1)

        let outcome = try DataResetManager.performLocalReset(
            defaults: defaults,
            runtime: runtime
        )

        #expect(outcome == .deferredToNextLaunch)
        #expect(runtime.reloadCount == 1)

        let feeds = try ModelContext(container).fetch(FetchDescriptor<RSSFeed>())
        #expect(feeds.count == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Folder>()).count == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Article>()).count == 0)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))
        #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    /// After Apple unlink the sync flag is already false while the live
    /// runtime may still be CloudKit-backed. Local reset must still
    /// reload before touching feeds/folders.
    @Test func localResetReloadsEvenWhenSyncFlagAlreadyOff() throws {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerStaleContainer"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let context = ModelContext(container)
        let feed = RSSFeed(title: "Stale cloud", url: URL(string: "https://example.com/stale")!)
        context.insert(feed)
        context.insert(Folder(name: "Stale"))
        try context.save()

        let runtime = FakeRuntime(container: container)
        let outcome = try DataResetManager.performLocalReset(
            defaults: defaults,
            runtime: runtime
        )

        #expect(outcome == .completedInSession)
        #expect(runtime.reloadCount == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<RSSFeed>()).count == 0)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Folder>()).count == 0)
        #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    /// Same stale-container scenario, but the forced local reload fails:
    /// feeds/folders must remain untouched and the wipe is deferred.
    @Test func localResetWithSyncFlagOffButReloadFailureDefersWithoutTouchingFeeds() throws {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerStaleReloadFail"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let context = ModelContext(container)
        let feed = RSSFeed(title: "Keep", url: URL(string: "https://example.com/keep2")!)
        context.insert(feed)
        context.insert(Folder(name: "Keep2"))
        try context.save()

        let runtime = FakeRuntime(container: container)
        runtime.reloadError = NSError(domain: "DataResetManagerTests", code: 2)

        let outcome = try DataResetManager.performLocalReset(
            defaults: defaults,
            runtime: runtime
        )

        #expect(outcome == .deferredToNextLaunch)
        #expect(runtime.reloadCount == 1)

        let feeds = try ModelContext(container).fetch(FetchDescriptor<RSSFeed>())
        #expect(feeds.count == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Folder>()).count == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    @Test func successfulLocalResetWipesEverythingAndClearsPending() throws {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerSuccess"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let context = ModelContext(container)
        context.insert(RSSFeed(title: "Gone", url: URL(string: "https://example.com/gone")!))
        context.insert(Folder(name: "Gone"))
        context.insert(User(email: "guest@wave.local", displayName: "Reader", firebaseUID: nil))
        try context.save()

        let runtime = FakeRuntime(container: container)
        let outcome = try DataResetManager.performLocalReset(
            defaults: defaults,
            runtime: runtime
        )

        #expect(outcome == .completedInSession)
        #expect(runtime.reloadCount == 1)
        #expect(try ModelContext(container).fetch(FetchDescriptor<RSSFeed>()).count == 0)
        #expect(try ModelContext(container).fetch(FetchDescriptor<Folder>()).count == 0)
        #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    @Test func applyLocalResetDefaultsForcesSyncOffAndRestart() {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerDefaults"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!

        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set("unread", forKey: Constants.UserDefaultsKeys.homeReadFilter)
        defaults.set(true, forKey: "\(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix).apple-1")

        DataResetManager.applyLocalResetDefaults(defaults, deferWipeToNextLaunch: true)

        #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))
        #expect(defaults.string(forKey: Constants.UserDefaultsKeys.homeReadFilter) == nil)
        #expect(!defaults.bool(forKey: "\(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix).apple-1"))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    @Test func ensureLocalOnlyContainerForcesReloadAndDisablesSync() throws {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerEnsureLocal"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let runtime = FakeRuntime(container: container)
        try DataResetManager.ensureLocalOnlyContainer(defaults: defaults, runtime: runtime)

        #expect(runtime.reloadCount == 1)
        #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    @Test func pendingWipeRunsWhenSyncOff() throws {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerPending"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe)

        let context = ModelContext(container)
        context.insert(RSSFeed(title: "Seed", url: URL(string: "perf-seed://feed/0")!))
        try context.save()

        DataResetManager.performPendingLocalWipeIfNeeded(container: container, defaults: defaults)

        #expect(try ModelContext(container).fetch(FetchDescriptor<RSSFeed>()).count == 0)
        #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }

    @Test func pendingWipeSkipsWhenSyncStillOn() throws {
        let suiteName = "com.buildingvibes.wave.tests.DataResetManagerPendingBlocked"
        UserDefaults().removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe)

        let context = ModelContext(container)
        context.insert(RSSFeed(title: "Keep for safety", url: URL(string: "https://example.com/x")!))
        try context.save()

        DataResetManager.performPendingLocalWipeIfNeeded(container: container, defaults: defaults)

        #expect(try ModelContext(container).fetch(FetchDescriptor<RSSFeed>()).count == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))
        #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))

        UserDefaults().removePersistentDomain(forName: suiteName)
    }
}
