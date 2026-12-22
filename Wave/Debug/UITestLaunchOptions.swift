#if DEBUG
import Foundation
import SwiftData

/// DEBUG-only launch options for `WaveUITests`. Never compiled into Release.
///
/// `WAVE_UITEST_SKIP_ONBOARDING` finishes onboarding as a local guest via
/// `DebugOnboarding.completeAsGuest`, so a fresh simulator lands on Start
/// (`home.root`). The iCloud-sync refusal lives in `DebugOnboarding`.
enum UITestLaunchOptions {
    nonisolated static let skipOnboardingArgument = "WAVE_UITEST_SKIP_ONBOARDING"
    /// Opens an isolated in-memory local container instead of disk stores (never compiled into Release).
    nonisolated static let inMemoryStoreArgument = "WAVE_UITEST_IN_MEMORY"
    nonisolated static let guestDisplayName = "UI Test"

    /// True when a DEBUG UI test requested an isolated in-memory launch
    /// (never active in unit tests or Release builds).
    nonisolated static func isIsolatedInMemoryLaunch(
        arguments: [String] = ProcessInfo.processInfo.arguments,
        isRunningTests: Bool = Constants.Runtime.isRunningTests
    ) -> Bool {
        !isRunningTests && arguments.contains(inMemoryStoreArgument)
    }

    enum Outcome: Equatable {
        case notRequested
        case refusedSyncEnabled
        case completed
        case failed
    }

    /// Launch entry point used by `WaveApp`.
    static func runFromLaunch(container: ModelContainer) {
        let outcome = apply(
            arguments: ProcessInfo.processInfo.arguments,
            defaults: .standard,
            context: ModelContext(container)
        )
        if outcome != .notRequested {
            print("[UITestLaunchOptions] skip onboarding: \(outcome)")
        }
    }

    static func apply(
        arguments: [String],
        defaults: UserDefaults,
        context: ModelContext
    ) -> Outcome {
        guard arguments.contains(skipOnboardingArgument) else { return .notRequested }
        switch DebugOnboarding.completeAsGuest(
            displayName: guestDisplayName,
            defaults: defaults,
            in: context
        ) {
        case .refusedSyncEnabled: return .refusedSyncEnabled
        case .completed: return .completed
        case .failed: return .failed
        }
    }
}
#endif
