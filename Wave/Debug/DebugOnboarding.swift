#if DEBUG
import Foundation
import SwiftData

/// Shared DEBUG-only helper that finishes onboarding as a local guest through
/// the real account path (`AccountManager`). Never compiled into Release.
///
/// Single place for the iCloud-sync guard: refuses whenever `useICloudSync`
/// is enabled, so neither demo runs nor UI tests can create or modify an
/// account while iCloud sync is active.
enum DebugOnboarding {
    enum Outcome: Equatable {
        case refusedSyncEnabled
        case completed
        case failed
    }

    /// Finishes onboarding through the real account path: primary user via
    /// `AccountManager`, name via `updateProfile`, then the same flag
    /// `CompletionScreen` sets. Only a guest created here gets `displayName`;
    /// an existing user keeps name, picture and Apple link (a half-finished
    /// onboarding is only marked done). No categories are seeded.
    @discardableResult
    static func completeAsGuest(
        displayName: String,
        defaults: UserDefaults = .standard,
        in context: ModelContext
    ) -> Outcome {
        guard !defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) else {
            return .refusedSyncEnabled
        }
        do {
            let manager = AccountManager(modelContext: context)
            let existing = try manager.loadPrimaryUser()
            if existing?.hasCompletedOnboarding == true { return .completed }
            let user = try existing ?? manager.loadOrCreatePrimaryUser()
            if existing == nil {
                try manager.updateProfile(name: displayName, imageData: nil)
            }
            user.hasCompletedOnboarding = true
            try context.save()
            return .completed
        } catch {
            context.rollback()
            print("[Onboarding] could not finish onboarding as guest: \(error)")
            return .failed
        }
    }
}
#endif
