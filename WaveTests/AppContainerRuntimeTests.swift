import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
private var retainedRuntimeInstances: [AppContainerRuntime] = []

@MainActor
struct AppContainerRuntimeTests {
    private static func makeIsolatedContainer() throws -> ModelContainer {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self, SyncedProfile.self])
        let cloudSchema = Schema([RSSFeed.self, Folder.self, SyncedProfile.self])
        let localSchema = Schema([Article.self, User.self, ReadingProgress.self, FeedLocalState.self])

        let cloudConfiguration = ModelConfiguration(
            "RuntimeCloud-\(UUID().uuidString)",
            schema: cloudSchema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )

        let localConfiguration = ModelConfiguration(
            "RuntimeLocal-\(UUID().uuidString)",
            schema: localSchema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )

        return try ModelContainer(for: schema, configurations: [cloudConfiguration, localConfiguration])
    }

    @Test func reloadForCurrentPolicyIncrementsGeneration() throws {
        let runtime = AppContainerRuntime(
            initialContainer: try Self.makeIsolatedContainer(),
            containerBuilder: { try Self.makeIsolatedContainer() }
        )
        retainedRuntimeInstances.append(runtime)

        #expect(runtime.generation == 0)

        try runtime.reloadForCurrentPolicy()

        #expect(runtime.generation == 1)
    }

    @Test func reloadForCurrentPolicyReplacesContainerInstance() throws {
        let runtime = AppContainerRuntime(
            initialContainer: try Self.makeIsolatedContainer(),
            containerBuilder: { try Self.makeIsolatedContainer() }
        )
        retainedRuntimeInstances.append(runtime)
        let initialIdentifier = ObjectIdentifier(runtime.modelContainer)

        try runtime.reloadForCurrentPolicy()
        let reloadedIdentifier = ObjectIdentifier(runtime.modelContainer)

        #expect(initialIdentifier != reloadedIdentifier)
    }

    @Test func reloadForCurrentPolicyRearmsAPendingIntentClaim() throws {
        let center = IntentRouteCenter()
        let runtime = AppContainerRuntime(
            initialContainer: try Self.makeIsolatedContainer(),
            containerBuilder: { try Self.makeIsolatedContainer() },
            intentRouteCenter: center
        )
        retainedRuntimeInstances.append(runtime)

        let id = UUID()
        center.pendingArticleRoute = ArticleRoute(articleID: id, translate: true)
        #expect(center.claimNavigation(forLayout: .compact)?.articleID == id)
        #expect(center.claimNavigation(forLayout: .compact) == nil)

        try runtime.reloadForCurrentPolicy()

        #expect(center.claimNavigation(forLayout: .compact)?.articleID == id)
        #expect(runtime.generation == 1)
    }
}
