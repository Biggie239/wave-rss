import Foundation

/// Settings sign-out: drop the Apple link, then detach CloudKit in-session
/// with the same `ensureLocalOnlyContainer` path as a local reset.
@MainActor
enum AppleUnlinkCoordinator {
    enum Outcome: Equatable {
        /// Live container was rebuilt with `cloudKitDatabase: .none`.
        case switchedToLocalOnly
        /// Policy is local-only but the reload failed; next launch must retry.
        case restartRequired
    }

    static func unlink(
        using accountManager: AccountManager,
        defaults: UserDefaults = .standard,
        runtime: AppContainerProviding
    ) throws -> Outcome {
        try accountManager.unlinkApple()
        do {
            try DataResetManager.ensureLocalOnlyContainer(defaults: defaults, runtime: runtime)
            defaults.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
            return .switchedToLocalOnly
        } catch {
            defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
            return .restartRequired
        }
    }
}
