import Foundation
import SwiftData

/// Owns Apple-link → CloudKit activate → returning-user probe.
/// Shared by onboarding and Settings so ordering stays pull-first
/// (never overwrite a cloud card with onboarding placeholders during the splash).
///
/// Draft profile push is **not** done here on timeout — CompletionScreen
/// (or an explicit new-user save) pushes only when no usable cloud profile
/// exists, so a late CloudKit card at t+9s can still win.
@MainActor
enum ReturningUserLinkCoordinator {

    enum Outcome: Equatable {
        /// Remote feeds/folders/usable profile found; onboarding should end.
        case adoptedReturningUser
        /// No remote life within the splash window — continue as new user.
        case continueAsNewUser
        /// Container reload deferred; cold launch will finish restore.
        case deferredActivation
        case linkFailed(String)
    }

    /// Links Apple, activates sync when required, then probes for remote data.
    /// Does not push a local draft on timeout (safer vs late CloudKit arrivals).
    static func linkAndRestore(
        userID: String,
        email: String?,
        fullName: PersonNameComponents?,
        modelContext: ModelContext,
        reloader: AppContainerProviding
    ) async -> Outcome {
        do {
            _ = try AccountManager(modelContext: modelContext).linkApple(
                userID: userID,
                email: email,
                fullName: fullName
            )
        } catch {
            return .linkFailed(error.localizedDescription)
        }

        var context = modelContext
        if UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) {
            let activation = await OnboardingSyncActivationManager().activateIfNeeded(reloader: reloader)
            if activation == .deferredToNextLaunch {
                ReturningUserProbeManager.markTimedOutContinuing(appleUserID: userID)
                return .deferredActivation
            }
            context = liveContext(after: activation, original: modelContext, reloader: reloader)
        }

        let deadline = DispatchTime.now().uptimeNanoseconds + ReturningUserProbeManager.timeoutNanoseconds
        while DispatchTime.now().uptimeNanoseconds < deadline {
            if pollAndAdoptIfReady(appleUserID: userID, in: context) {
                return .adoptedReturningUser
            }
            try? await Task.sleep(nanoseconds: ReturningUserProbeManager.pollingIntervalNanoseconds)
        }

        ReturningUserProbeManager.markTimedOutContinuing(appleUserID: userID)
        return .continueAsNewUser
    }

    /// Whether a new-user draft may be written to CloudKit after the probe.
    /// False while a usable cloud profile already exists (pull wins).
    static func shouldPushDraftProfile(hasUsableCloudProfile: Bool) -> Bool {
        !hasUsableCloudProfile
    }

    /// After a returning-user adoption, keeps the name and photo typed during
    /// onboarding and sends them to iCloud right away, so a reinstall brings
    /// them back. Adoption can win on a feed before the real profile card
    /// arrives, so the draft is marked provisional: it fills only fields the
    /// adoption left undecided and travels with `provisionalStamp`, which any
    /// real profile value beats in pull and duplicate merge.
    static func keepOnboardingDraftAsLocalFallback(
        name: String,
        imageData: Data?,
        in context: ModelContext
    ) throws {
        guard let user = try AccountManager(modelContext: context).loadPrimaryUser() else { return }
        var didChange = false

        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if ProfileSyncService.isPlaceholderDisplayName(user.displayName),
           !ProfileSyncService.isPlaceholderDisplayName(normalizedName) {
            user.displayName = normalizedName
            user.nameIsProvisional = true
            didChange = true
        }

        // An applied cloud image state (including a deliberate removal) is
        // decided; only a never-touched photo slot takes the draft.
        let imageStateUndecided = user.cloudImageAppliedAt == Date(timeIntervalSince1970: 0)
        if imageStateUndecided,
           user.profileImageData?.isEmpty ?? true,
           let imageData, !imageData.isEmpty {
            user.profileImageData = ImageDownsampler.downsample(imageData)
            user.imageIsProvisional = true
            didChange = true
        }

        if didChange {
            try context.save()
            try ProfileSyncService.pushFromLocalUser(user, in: context)
        }
    }

    /// Saves and pushes the name and photo typed during onboarding unless the
    /// cloud already holds a usable profile (pull wins). Used by the finish
    /// screen of a new user.
    static func applyOnboardingDraftIfCloudHasNone(
        name: String,
        imageData: Data?,
        in context: ModelContext
    ) throws {
        let accountManager = AccountManager(modelContext: context)
        let hasCloudProfile = (try? ProfileSyncService.hasUsableCloudProfile(
            appleUserID: try accountManager.loadPrimaryUser()?.appleUserID,
            in: context
        )) ?? false
        guard shouldPushDraftProfile(hasUsableCloudProfile: hasCloudProfile) else { return }

        let normalizedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ProfileSyncService.isPlaceholderDisplayName(normalizedName) {
            try accountManager.updateProfile(name: normalizedName, imageData: imageData)
        } else if let imageData {
            try accountManager.updateProfile(name: nil, imageData: imageData)
        }
    }

    /// Settings / background: activate if needed, then adopt or apply profile
    /// without blocking on the full splash window.
    static func activateAndAdoptIfPossible(
        appleUserID: String,
        modelContext: ModelContext,
        reloader: AppContainerProviding
    ) async -> Outcome {
        var context = modelContext
        if UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) {
            let activation = await OnboardingSyncActivationManager().activateIfNeeded(reloader: reloader)
            if activation == .deferredToNextLaunch {
                ReturningUserProbeManager.markTimedOutContinuing(appleUserID: appleUserID)
                return .deferredActivation
            }
            context = liveContext(after: activation, original: modelContext, reloader: reloader)
        }

        if pollAndAdoptIfReady(appleUserID: appleUserID, in: context) {
            return .adoptedReturningUser
        }
        _ = try? ProfileSyncService.applyCloudToLocalIfNeeded(in: context)
        return .continueAsNewUser
    }

    /// An in-session activation replaces the container, and a context never
    /// outlives its container: fetching on the caller's context would crash.
    static func liveContext(
        after activation: OnboardingSyncActivationResult,
        original: ModelContext,
        reloader: AppContainerProviding
    ) -> ModelContext {
        activation == .activatedInSession ? reloader.modelContainer.mainContext : original
    }

    static func pollAndAdoptIfReady(appleUserID: String, in context: ModelContext) -> Bool {
        let feeds = (try? context.fetch(FetchDescriptor<RSSFeed>())) ?? []
        let folders = (try? context.fetch(FetchDescriptor<Folder>())) ?? []
        let hasProfile = (try? ProfileSyncService.hasUsableCloudProfile(
            appleUserID: appleUserID,
            in: context
        )) ?? false

        guard ReturningUserProbeManager.hasRemoteSignals(
            feedsCount: feeds.count,
            foldersCount: folders.count,
            hasCloudProfile: hasProfile
        ) else {
            return false
        }

        return (try? ReturningUserProbeManager.adoptReturningUser(in: context)) == true
    }
}
