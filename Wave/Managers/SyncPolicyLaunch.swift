import Foundation

/// UserDefaults-only sync-policy steps that must run before SwiftData exists.
///
/// Apple-link enforcement still needs a `User` row and therefore runs after
/// the container is built. This type covers the cases that would otherwise
/// open a CloudKit stack against an already-local policy.
enum SyncPolicyLaunch {
    /// Aligns flags that can be known without SwiftData, then
    /// `ModelContainerFactory.current` may be read.
    ///
    /// - Pending local wipe always detaches CloudKit (same as the previous
    ///   inline `WaveApp` guard).
    /// - An **explicit** `appleAccountLinked == false` also detaches CloudKit
    ///   (unlink / enforce). A missing key is left alone so an iCloud wipe
    ///   can keep `useICloudSync` on for remote delete export (B-011).
    static func prepareDefaultsBeforeContainer(defaults: UserDefaults = .standard) {
        // Outstanding iCloud-delete export must keep CloudKit attached,
        // even if a local-wipe flag or unlink mirror would otherwise detach.
        if defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) {
            defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
            return
        }

        if defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe) {
            defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        }

        if defaults.object(forKey: Constants.UserDefaultsKeys.appleAccountLinked) != nil,
           defaults.bool(forKey: Constants.UserDefaultsKeys.appleAccountLinked) == false {
            defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        }
    }

    /// After the live container exists: keep the restart flag when this
    /// launch still had to correct policy (the just-built container is stale),
    /// otherwise the container matches and the prompt can retire.
    static func reconcileRestartFlag(
        policyWasCorrectedAfterContainerBuild: Bool,
        defaults: UserDefaults = .standard
    ) {
        if policyWasCorrectedAfterContainerBuild == false {
            defaults.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
        }
    }
}
