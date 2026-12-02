import Testing
import Foundation
import SwiftData
@testable import Wave

/// Verifies the "current container" contract of `ModelContainerFactory`:
/// after a reload, `current` must be a NEW container and identical to the
/// instance the reload returned — this is what keeps App Intents and the
/// UI on the same container when `AppContainerRuntime` swaps containers
/// (e.g. when the user activates iCloud sync during onboarding).
///
/// The companion contract — that `reloadCurrent()` is strictly throwing (no
/// fallback) — is pinned by `OnboardingSyncActivationManagerTests`:
/// `testActivateIfNeededReturnsDeferredToNextLaunchOnReloadError` injects a
/// throwing `FakeReloader` and asserts `.deferredToNextLaunch` +
/// `syncPolicyRestartRequired == true`. That test is the regression guard for
/// the P2 where `buildWithFallback` was silently swallowing CloudKit errors
/// during runtime reloads.
@Suite(.tags(.intents))
@MainActor
struct ModelContainerFactoryTests {

    @Test func reloadCurrentSwapsAndPublishesTheNewContainer() throws {
        let before = ModelContainerFactory.current

        // `current` is process-global mutable state — rebuild it once more
        // after this test so later tests never observe the mid-test swap.
        // `try?` is intentional in teardown: if the reload fails here the
        // test suite keeps running; the throw semantics are covered by
        // OnboardingSyncActivationManagerTests (throwing FakeReloader).
        defer {
            _ = try? ModelContainerFactory.reloadCurrent()
        }

        let reloaded = try ModelContainerFactory.reloadCurrent()

        #expect(ObjectIdentifier(reloaded) != ObjectIdentifier(before))
        #expect(ObjectIdentifier(ModelContainerFactory.current) == ObjectIdentifier(reloaded))
    }

    @Test func reloadCurrentDropsBackgroundRefreshCachedContainer() throws {
        _ = BackgroundRefreshManager.shared
        let dummy = try Self.makeIsolatedContainer()
        BackgroundRefreshManager.shared.cachedModelContainerForTesting = dummy
        defer {
            BackgroundRefreshManager.shared.dropCachedModelContainer()
            _ = try? ModelContainerFactory.reloadCurrent()
        }

        #expect(BackgroundRefreshManager.shared.cachedModelContainerForTesting != nil)
        _ = try ModelContainerFactory.reloadCurrent()
        #expect(BackgroundRefreshManager.shared.cachedModelContainerForTesting == nil)
    }

    @Test func setCurrentDropsBackgroundRefreshCachedContainer() throws {
        _ = BackgroundRefreshManager.shared
        let dummy = try Self.makeIsolatedContainer()
        let injected = try Self.makeIsolatedContainer()
        let previous = ModelContainerFactory.current
        BackgroundRefreshManager.shared.cachedModelContainerForTesting = dummy
        defer {
            BackgroundRefreshManager.shared.dropCachedModelContainer()
            ModelContainerFactory.setCurrent(previous)
        }

        #expect(BackgroundRefreshManager.shared.cachedModelContainerForTesting != nil)
        ModelContainerFactory.setCurrent(injected)
        #expect(BackgroundRefreshManager.shared.cachedModelContainerForTesting == nil)
    }

    private static func makeIsolatedContainer() throws -> ModelContainer {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let cloudSchema = Schema([RSSFeed.self, Folder.self, SyncedProfile.self])
        let localSchema = Schema([Article.self, User.self, ReadingProgress.self, ReadingProfile.self, ReadingStats.self, FeedLocalState.self])
        let cloudConfiguration = ModelConfiguration(
            "FactoryCloud-\(UUID().uuidString)",
            schema: cloudSchema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let localConfiguration = ModelConfiguration(
            "FactoryLocal-\(UUID().uuidString)",
            schema: localSchema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [cloudConfiguration, localConfiguration])
    }
}
