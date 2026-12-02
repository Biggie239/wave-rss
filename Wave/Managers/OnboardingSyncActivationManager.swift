import Foundation
import SwiftData

enum OnboardingSyncActivationResult: Equatable {
    case notNeeded
    case activatedInSession
    case deferredToNextLaunch
}

protocol AppContainerReloading: AnyObject {
    @MainActor func reloadForCurrentPolicy() throws
}

/// Reloader that also exposes the live container so a local reset can
/// wipe against the post-detach store after a successful reload.
protocol AppContainerProviding: AppContainerReloading {
    @MainActor var modelContainer: ModelContainer { get }
}

@MainActor
struct OnboardingSyncActivationManager {
    private actor ResolutionGate {
        private var hasResolved = false

        func tryResolve() -> Bool {
            guard !hasResolved else { return false }
            hasResolved = true
            return true
        }
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func activateIfNeeded(
        reloader: AppContainerReloading,
        timeoutNanoseconds: UInt64 = 3_000_000_000
    ) async -> OnboardingSyncActivationResult {
        let restartKey = Constants.UserDefaultsKeys.syncPolicyRestartRequired
        guard defaults.bool(forKey: restartKey) else {
            return .notNeeded
        }

        let gate = ResolutionGate()
        let result = await withCheckedContinuation { continuation in
            Task { @MainActor in
                let candidate: OnboardingSyncActivationResult
                do {
                    try reloader.reloadForCurrentPolicy()
                    candidate = .activatedInSession
                } catch {
                    candidate = .deferredToNextLaunch
                }

                if await gate.tryResolve() {
                    continuation.resume(returning: candidate)
                }
            }

            Task.detached {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                if await gate.tryResolve() {
                    continuation.resume(returning: .deferredToNextLaunch)
                }
            }
        }

        switch result {
        case .notNeeded:
            defaults.set(false, forKey: restartKey)
        case .activatedInSession:
            defaults.set(false, forKey: restartKey)
        case .deferredToNextLaunch:
            defaults.set(true, forKey: restartKey)
        }

        return result
    }
}
