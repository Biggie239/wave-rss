#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import Wave

@MainActor
struct UITestLaunchOptionsTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema([User.self])
        let configuration = TestStores.configuration(
            "Tests-UITestLaunch-\(UUID().uuidString)",
            schema: schema
        )
        return ModelContext(try ModelContainer(for: schema, configurations: [configuration]))
    }

    private func withDefaults(syncEnabled: Bool, body: (UserDefaults) throws -> Void) throws {
        let suiteName = "com.buildingvibes.wave.tests.UITestLaunchOptions.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(syncEnabled, forKey: Constants.UserDefaultsKeys.useICloudSync)
        try body(defaults)
    }

    @Test func argumentNameMatchesUITests() {
        #expect(UITestLaunchOptions.skipOnboardingArgument == "WAVE_UITEST_SKIP_ONBOARDING")
        #expect(UITestLaunchOptions.inMemoryStoreArgument == "WAVE_UITEST_IN_MEMORY")
    }

    @Test func isolatedInMemoryLaunchOnlyOutsideUnitTestsWithArgument() {
        #expect(!UITestLaunchOptions.isIsolatedInMemoryLaunch(arguments: ["Wave"], isRunningTests: false))
        #expect(!UITestLaunchOptions.isIsolatedInMemoryLaunch(
            arguments: ["Wave", UITestLaunchOptions.inMemoryStoreArgument],
            isRunningTests: true
        ))
        #expect(UITestLaunchOptions.isIsolatedInMemoryLaunch(
            arguments: ["Wave", UITestLaunchOptions.inMemoryStoreArgument],
            isRunningTests: false
        ))
    }

    @Test func pendingLocalWipeSurvivesNonPersistentLaunchAndRunsOnPersistentLaunch() throws {
        let schema = Schema([
            RSSFeed.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self, FeedLocalState.self
        ])
        let config = TestStores.configuration(
            "Tests-UITestPendingWipe-\(UUID().uuidString)",
            schema: schema
        )
        let container = try ModelContainer(for: schema, configurations: [config])
        let context = ModelContext(container)
        let feedURL = try #require(URL(string: "https://example.com/feed.xml"))
        context.insert(RSSFeed(title: "Persisted Feed", url: feedURL))
        try context.save()

        try withDefaults(syncEnabled: false) { defaults in
            defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe)

            // Isolated / non-persistent launch must preserve both data and marker.
            DataResetManager.performPendingLocalWipeIfNeeded(
                container: container,
                defaults: defaults,
                isPersistentContainer: false
            )
            #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))
            let countAfterIsolated = try context.fetchCount(FetchDescriptor<RSSFeed>())
            #expect(countAfterIsolated == 1)

            // Subsequent regular persistent launch executes the wipe and clears the marker.
            DataResetManager.performPendingLocalWipeIfNeeded(
                container: container,
                defaults: defaults,
                isPersistentContainer: true
            )
            #expect(!defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))
            let countAfterRegular = try context.fetchCount(FetchDescriptor<RSSFeed>())
            #expect(countAfterRegular == 0)
        }
    }

    @Test func withoutArgumentNothingHappens() throws {
        let context = try makeContext()
        try withDefaults(syncEnabled: false) { defaults in
            let outcome = UITestLaunchOptions.apply(
                arguments: ["Wave"], defaults: defaults, context: context
            )
            #expect(outcome == .notRequested)
            let userCount = try context.fetchCount(FetchDescriptor<User>())
            #expect(userCount == 0)
        }
    }

    @Test func refusesWhileICloudSyncIsEnabled() throws {
        let context = try makeContext()
        try withDefaults(syncEnabled: true) { defaults in
            let outcome = UITestLaunchOptions.apply(
                arguments: ["Wave", UITestLaunchOptions.skipOnboardingArgument],
                defaults: defaults,
                context: context
            )
            #expect(outcome == .refusedSyncEnabled)
            let userCount = try context.fetchCount(FetchDescriptor<User>())
            #expect(userCount == 0)
        }
    }

    @Test func finishesOnboardingAsLocalGuestAndIsIdempotent() throws {
        let context = try makeContext()
        let arguments = ["Wave", UITestLaunchOptions.skipOnboardingArgument]
        try withDefaults(syncEnabled: false) { defaults in
            #expect(UITestLaunchOptions.apply(arguments: arguments, defaults: defaults, context: context) == .completed)
            let user = try #require(try AccountManager(modelContext: context).loadPrimaryUser())
            #expect(user.hasCompletedOnboarding)
            #expect(user.appleUserID == nil)
            #expect(user.displayName == UITestLaunchOptions.guestDisplayName)

            #expect(UITestLaunchOptions.apply(arguments: arguments, defaults: defaults, context: context) == .completed)
            let userCount = try context.fetchCount(FetchDescriptor<User>())
            #expect(userCount == 1)
        }
    }
}
#endif
