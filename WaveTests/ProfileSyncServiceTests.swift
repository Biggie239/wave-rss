import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct ProfileSyncServiceTests {

    private func makeContext() throws -> ModelContext {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    @Test func placeholderNamesNeverPushed() throws {
        let context = try makeContext()
        let user = User(email: "a@b.c", displayName: "Reader")
        user.appleUserID = "apple.1"
        context.insert(user)
        try context.save()

        try ProfileSyncService.pushFromLocalUser(user, in: context)

        let profiles = try context.fetch(FetchDescriptor<SyncedProfile>())
        #expect(profiles.isEmpty || profiles.first?.displayName == nil)
    }

    @Test func realNamePushesAndPullsOntoPlaceholder() throws {
        let context = try makeContext()

        let cloud = SyncedProfile(appleUserID: "apple.1")
        cloud.displayName = "Alex"
        cloud.nameUpdatedAt = Date()
        context.insert(cloud)

        let user = User(email: "a@b.c", displayName: "Reader")
        user.appleUserID = "apple.1"
        context.insert(user)
        try context.save()

        let changed = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)
        #expect(changed)
        #expect(user.displayName == "Alex")
    }

    @Test func imageClearedPropagates() throws {
        let context = try makeContext()
        let user = User(email: "a@b.c", displayName: "Alex")
        user.appleUserID = "apple.1"
        user.profileImageData = Data([0x01, 0x02, 0x03])
        context.insert(user)

        let cloud = SyncedProfile(appleUserID: "apple.1")
        cloud.imageCleared = true
        cloud.imageUpdatedAt = Date()
        context.insert(cloud)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)
        #expect(user.profileImageData == nil)
    }

    @Test func imageClearedAloneIsNotUsableCloudProfile() throws {
        let context = try makeContext()
        let cloud = SyncedProfile(appleUserID: "apple.cleared")
        cloud.imageCleared = true
        cloud.imageUpdatedAt = Date()
        context.insert(cloud)
        try context.save()

        let usable = try ProfileSyncService.hasUsableCloudProfile(
            appleUserID: "apple.cleared",
            in: context
        )
        #expect(!usable)
        #expect(!ReturningUserProbeManager.hasRemoteSignals(
                feedsCount: 0,
                foldersCount: 0,
                hasCloudProfile: usable
            ))
    }

    @Test func duplicateProfilesAreMergedOnFetch() throws {
        let context = try makeContext()
        let older = SyncedProfile(appleUserID: "apple.dup")
        older.displayName = "Old"
        older.nameUpdatedAt = Date(timeIntervalSince1970: 100)
        older.updatedAt = Date(timeIntervalSince1970: 100)
        context.insert(older)

        let newer = SyncedProfile(appleUserID: "apple.dup")
        newer.displayName = "New"
        newer.nameUpdatedAt = Date(timeIntervalSince1970: 200)
        newer.updatedAt = Date(timeIntervalSince1970: 200)
        context.insert(newer)
        try context.save()

        let user = User(email: "a@b.c", displayName: "Reader")
        user.appleUserID = "apple.dup"
        context.insert(user)
        try context.save()

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)

        let remaining = try context.fetch(FetchDescriptor<SyncedProfile>(
            predicate: #Predicate { $0.appleUserID == "apple.dup" }
        ))
        #expect(remaining.count == 1)
        #expect(remaining.first?.displayName == "New")
        #expect(user.displayName == "New")
    }

    @Test func pushRealNameCreatesCloudCard() throws {
        let context = try makeContext()
        let user = User(email: "a@b.c", displayName: "Alex")
        user.appleUserID = "apple.1"
        context.insert(user)
        try context.save()

        try ProfileSyncService.pushFromLocalUser(user, in: context)

        let profiles = try context.fetch(FetchDescriptor<SyncedProfile>())
        #expect(profiles.count == 1)
        #expect(profiles.first?.displayName == "Alex")
        #expect(profiles.first?.appleUserID == "apple.1")
    }
}

extension ProcessGlobalUserDefaultsTests {
@MainActor
final class ReturningUserProbeManagerTests {
    init() {
        Self.clearProbeKeys()
    }

    nonisolated deinit {
        Self.clearProbeKeys()
    }

    nonisolated private static func clearProbeKeys() {
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys
        where key.hasPrefix(Constants.UserDefaultsKeys.returningUserProbeCompletedPrefix)
            || key.hasPrefix(Constants.UserDefaultsKeys.returningUserProbeTimedOutPrefix)
            || key.hasPrefix(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix) {
            defaults.removeObject(forKey: key)
        }
    }

    @Test func shouldRunProbeRequiresAppleAndSync() {
        #expect(!ReturningUserProbeManager.shouldRunProbe(
                appleUserID: nil,
                isICloudSyncEnabled: true,
                syncPolicyRestartRequired: false
            ))
        #expect(!ReturningUserProbeManager.shouldRunProbe(
                appleUserID: "a",
                isICloudSyncEnabled: false,
                syncPolicyRestartRequired: false
            ))
        #expect(!ReturningUserProbeManager.shouldRunProbe(
                appleUserID: "a",
                isICloudSyncEnabled: true,
                syncPolicyRestartRequired: true
            ))
        #expect(ReturningUserProbeManager.shouldRunProbe(
                appleUserID: "a",
                isICloudSyncEnabled: true,
                syncPolicyRestartRequired: false
            ))
    }

    @Test func remoteSignals() {
        #expect(ReturningUserProbeManager.hasRemoteSignals(feedsCount: 1, foldersCount: 0, hasCloudProfile: false))
        #expect(ReturningUserProbeManager.hasRemoteSignals(feedsCount: 0, foldersCount: 0, hasCloudProfile: true))
        #expect(!ReturningUserProbeManager.hasRemoteSignals(feedsCount: 0, foldersCount: 0, hasCloudProfile: false))
    }

    @Test func adoptMarksOnboardingComplete() throws {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let user = User(email: "a@b.c", displayName: "Reader")
        user.appleUserID = "apple.probe"
        user.hasCompletedOnboarding = false
        context.insert(user)

        let profile = SyncedProfile(appleUserID: "apple.probe")
        profile.displayName = "Sam"
        profile.nameUpdatedAt = Date()
        context.insert(profile)
        try context.save()

        let ok = try ReturningUserProbeManager.adoptReturningUser(in: context)
        #expect(ok)
        #expect(user.hasCompletedOnboarding)
        #expect(user.displayName == "Sam")
        #expect(UserDefaults.standard.bool(
                forKey: ReturningUserProbeManager.completionKey(for: "apple.probe")
            ))
        // Cloud card must still be Sam — adopt is pull-only, no placeholder push.
        let cards = try context.fetch(FetchDescriptor<SyncedProfile>(
            predicate: #Predicate { $0.appleUserID == "apple.probe" }
        ))
        #expect(cards.first?.displayName == "Sam")
    }

    @Test func imageClearedOnlyDoesNotAdopt() throws {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)

        let user = User(email: "a@b.c", displayName: "Reader")
        user.appleUserID = "apple.empty"
        user.hasCompletedOnboarding = false
        context.insert(user)

        let profile = SyncedProfile(appleUserID: "apple.empty")
        profile.imageCleared = true
        profile.imageUpdatedAt = Date()
        context.insert(profile)
        try context.save()

        #expect(!ReturningUserLinkCoordinator.pollAndAdoptIfReady(
                appleUserID: "apple.empty",
                in: context
            ))
        #expect(!user.hasCompletedOnboarding)
    }

    @Test func shouldPushDraftOnlyWithoutUsableCloudProfile() {
        #expect(ReturningUserLinkCoordinator.shouldPushDraftProfile(hasUsableCloudProfile: false))
        #expect(!ReturningUserLinkCoordinator.shouldPushDraftProfile(hasUsableCloudProfile: true))
    }

    @Test func markFinishedWithoutRemoteLifeStopsProbe() {
        let appleID = "apple.finished.empty"
        #expect(ReturningUserProbeManager.shouldRunProbe(
                appleUserID: appleID,
                isICloudSyncEnabled: true,
                syncPolicyRestartRequired: false
            ))
        ReturningUserProbeManager.markFinishedWithoutRemoteLife(appleUserID: appleID)
        #expect(!ReturningUserProbeManager.shouldRunProbe(
                appleUserID: appleID,
                isICloudSyncEnabled: true,
                syncPolicyRestartRequired: false
            ))
    }
}
}

@MainActor
struct FeedURLCanonicalDedupTests {

    @Test func canonicalKeyIgnoresTrailingSlashAndFragment() {
        let a = URL(string: "https://Example.com/feed/")!
        let b = URL(string: "https://example.com/feed#x")!
        #expect(FeedSubscriptionService.canonicalFeedURLKey(a) == FeedSubscriptionService.canonicalFeedURLKey(b))
    }

    @Test func canonicalKeyUpgradesHTTP() {
        let http = URL(string: "http://example.com/rss")!
        let https = URL(string: "https://example.com/rss")!
        #expect(FeedSubscriptionService.canonicalFeedURLKey(http) == FeedSubscriptionService.canonicalFeedURLKey(https))
    }
}
