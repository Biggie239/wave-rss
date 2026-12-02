import Foundation
import SwiftData

/// Returning-user detection after Apple link + CloudKit container activation.
///
/// State machine (F-002):
/// - `idle` — no probe
/// - `waiting` — block UI with splash; watch for remote feeds/folders/profile
/// - `adopted` — cloud data found; skip empty onboarding / seeding
/// - `timedOutContinuing` — splash ended; keep adopting placeholders in background
@MainActor
enum ReturningUserProbeManager {

    enum Outcome: Equatable {
        case waiting
        case adopted
        case timedOutContinuing
        case notApplicable
    }

    static let timeoutNanoseconds: UInt64 = 8_000_000_000
    static let pollingIntervalNanoseconds: UInt64 = 500_000_000

    // MARK: - Persistence keys

    static func completionKey(for appleUserID: String) -> String {
        "\(Constants.UserDefaultsKeys.returningUserProbeCompletedPrefix).\(appleUserID)"
    }

    static func timedOutKey(for appleUserID: String) -> String {
        "\(Constants.UserDefaultsKeys.returningUserProbeTimedOutPrefix).\(appleUserID)"
    }

    static func shouldRunProbe(
        appleUserID: String?,
        isICloudSyncEnabled: Bool,
        syncPolicyRestartRequired: Bool
    ) -> Bool {
        guard isICloudSyncEnabled else { return false }
        guard !syncPolicyRestartRequired else { return false }
        guard let normalized = ProfileSyncService.normalizedAppleUserID(appleUserID) else {
            return false
        }
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: completionKey(for: normalized)) { return false }
        return true
    }

    static func isTimedOutContinuing(appleUserID: String?) -> Bool {
        guard let normalized = ProfileSyncService.normalizedAppleUserID(appleUserID) else {
            return false
        }
        return UserDefaults.standard.bool(forKey: timedOutKey(for: normalized))
    }

    static func markAdopted(appleUserID: String?) {
        guard let normalized = ProfileSyncService.normalizedAppleUserID(appleUserID) else { return }
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: completionKey(for: normalized))
        defaults.set(false, forKey: timedOutKey(for: normalized))
        // Align legacy first-sync guard so ContentView does not splash again.
        InitialSyncGuardManager.markGuardCompleted(appleUserID: normalized)
    }

    static func markTimedOutContinuing(appleUserID: String?) {
        guard let normalized = ProfileSyncService.normalizedAppleUserID(appleUserID) else { return }
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: timedOutKey(for: normalized))
        // Do NOT set completion yet — background adopt may still succeed.
    }

    /// Ends the probe for a new Apple-linked user with no remote life
    /// (empty library after onboarding). Prevents ContentView from
    /// re-running the ~8s background poll forever.
    static func markFinishedWithoutRemoteLife(appleUserID: String?) {
        markAdopted(appleUserID: appleUserID)
    }

    static func markFullyCompleted(appleUserID: String?) {
        markAdopted(appleUserID: appleUserID)
    }

    /// Snapshot check: remote-looking content already present?
    static func hasRemoteSignals(
        feedsCount: Int,
        foldersCount: Int,
        hasCloudProfile: Bool
    ) -> Bool {
        feedsCount > 0 || foldersCount > 0 || hasCloudProfile
    }

    /// Applies cloud profile onto local user and marks onboarding complete
    /// when adopting a returning user.
    @discardableResult
    static func adoptReturningUser(in context: ModelContext) throws -> Bool {
        let applied = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)
        let accountManager = AccountManager(modelContext: context)
        if let user = try accountManager.loadPrimaryUser() {
            if !user.hasCompletedOnboarding {
                user.hasCompletedOnboarding = true
                try context.save()
            }
            markAdopted(appleUserID: user.appleUserID)
            return true
        }
        _ = applied
        return false
    }

    /// Background path after splash timeout: adopt only when remote signals
    /// appear and local profile is still placeholder-ish.
    @discardableResult
    static func attemptBackgroundAdopt(in context: ModelContext) throws -> Bool {
        let feeds = try context.fetch(FetchDescriptor<RSSFeed>())
        let folders = try context.fetch(FetchDescriptor<Folder>())
        let users = try context.fetch(FetchDescriptor<User>())
        guard let user = AccountManager.primaryUser(from: users) else { return false }

        let hasProfile = try ProfileSyncService.hasUsableCloudProfile(
            appleUserID: user.appleUserID,
            in: context
        )
        guard hasRemoteSignals(
            feedsCount: feeds.count,
            foldersCount: folders.count,
            hasCloudProfile: hasProfile
        ) else {
            return false
        }

        _ = try ProfileSyncService.applyCloudToLocalIfNeeded(in: context)
        if !user.hasCompletedOnboarding {
            user.hasCompletedOnboarding = true
            try context.save()
        }
        markFullyCompleted(appleUserID: user.appleUserID)
        return true
    }
}
