import Observation
import SwiftData

@MainActor
@Observable
final class AppContainerRuntime: AppContainerProviding {
    @ObservationIgnored private(set) var modelContainer: ModelContainer
    private(set) var generation: Int = 0
    @ObservationIgnored private let containerBuilder: () throws -> ModelContainer
    @ObservationIgnored private let intentRouteCenter: IntentRouteCenter

    init(
        initialContainer: ModelContainer,
        containerBuilder: (() throws -> ModelContainer)? = nil,
        intentRouteCenter: IntentRouteCenter? = nil
    ) {
        self.modelContainer = initialContainer
        // Default builder goes THROUGH the factory so that
        // `ModelContainerFactory.current` and this runtime's published
        // container stay the same instance after a reload — App Intents
        // resolve their container from the factory and must never see a
        // stale one.
        self.containerBuilder = containerBuilder ?? { try ModelContainerFactory.reloadCurrent() }
        // Default `.shared` here, not as a default argument — default args
        // are nonisolated and cannot touch the MainActor singleton.
        self.intentRouteCenter = intentRouteCenter ?? .shared
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional.
    nonisolated deinit { }

    func reloadForCurrentPolicy() throws {
        let reloadedContainer = try containerBuilder()
        modelContainer = reloadedContainer
        // Re-arm before bumping generation: `ContentView.id(generation)` remounts
        // with an empty NavigationPath. If a Translate/open-article intent is
        // still pending, the old one-shot claim would otherwise stick and the
        // new tree would never push.
        intentRouteCenter.rearmNavigationClaimIfPending()
        generation += 1
    }
}
