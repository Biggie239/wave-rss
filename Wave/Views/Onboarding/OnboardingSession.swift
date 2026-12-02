import Observation
import PhotosUI
import SwiftUI

/// Onboarding progress that must outlive a container reload.
///
/// Turning on iCloud sync during Apple sign-in replaces the model container,
/// and `WaveApp` remounts `ContentView` (`.id(generation)`) so every query
/// binds to the new store. View `@State` dies with that remount: without this
/// holder the person lands back on the first onboarding page while the
/// restore is still running. `WaveApp` owns one instance outside the remount.
@MainActor
@Observable
final class OnboardingSession {
    var currentPage = 0
    var selectedCategories: Set<String> = []
    var userName = ""
    var selectedPhoto: PhotosPickerItem?
    var profileImageData: Data?
    var appleUserID: String?
    var skipCategorySeeding = false
    var nameFromApple = false
    var isProbingReturningUser = false
    var welcomeBackMessage: String?
    var appleSignInError: String?

    init() {}

    nonisolated deinit { }

    /// Back to a fresh first page, e.g. once onboarding finished so a later
    /// local reset starts over instead of resuming an old draft.
    func reset() {
        currentPage = 0
        selectedCategories = []
        userName = ""
        selectedPhoto = nil
        profileImageData = nil
        appleUserID = nil
        skipCategorySeeding = false
        nameFromApple = false
        isProbingReturningUser = false
        welcomeBackMessage = nil
        appleSignInError = nil
    }

    /// Runs the Apple link + returning-user restore and applies its outcome
    /// here. The restore activates sync, which remounts every onboarding
    /// view mid-await; only state on this long-lived object reaches the
    /// screen that is visible when the restore returns.
    func runAppleRestore(
        _ restore: @MainActor () async -> ReturningUserLinkCoordinator.Outcome,
        saveDraftAfterAdoption: @MainActor (_ name: String, _ imageData: Data?) -> Void
    ) async {
        isProbingReturningUser = true
        welcomeBackMessage = nil
        appleSignInError = nil

        // Draft as it stood when the person tapped sign-in; the probe overlay
        // blocks edits until the restore returns.
        let draftName = userName
        let draftImage = profileImageData

        switch await restore() {
        case .adoptedReturningUser:
            // Adoption ends onboarding right here, so the finish screen never
            // saves what was typed. Keep it as a fallback the cloud can replace.
            saveDraftAfterAdoption(draftName, draftImage)
            skipCategorySeeding = true
            welcomeBackMessage = String(localized: "Willkommen zurück")
        case .continueAsNewUser, .deferredActivation:
            break
        case .linkFailed(let message):
            appleSignInError = message
        }
        // Clear overlay promptly; an adopted flow ends via hasCompletedOnboarding.
        isProbingReturningUser = false
    }
}
