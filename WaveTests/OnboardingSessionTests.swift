import Foundation
import Testing
@testable import Wave

@MainActor
struct OnboardingSessionTests {
    @Test func resetReturnsToFreshFirstPage() {
        let session = OnboardingSession()
        session.currentPage = 1
        session.selectedCategories = ["tech"]
        session.userName = "Ada"
        session.profileImageData = Data([0x1])
        session.appleUserID = "apple-123"
        session.skipCategorySeeding = true
        session.nameFromApple = true
        session.isProbingReturningUser = true
        session.welcomeBackMessage = "Willkommen zurück"
        session.appleSignInError = "Fehler"

        session.reset()

        #expect(session.currentPage == 0)
        #expect(session.selectedCategories.isEmpty)
        #expect(session.userName.isEmpty)
        #expect(session.selectedPhoto == nil)
        #expect(session.profileImageData == nil)
        #expect(session.appleUserID == nil)
        #expect(!session.skipCategorySeeding)
        #expect(!session.nameFromApple)
        #expect(!session.isProbingReturningUser)
        #expect(session.welcomeBackMessage == nil)
        #expect(session.appleSignInError == nil)
    }

    /// Session seam behind the device bug: the restore's sync activation
    /// remounts the onboarding screen while the restore is suspended. This
    /// does not host views or bump a generation; it checks that the draft and
    /// the restore result stay on the session across a suspended await, which
    /// is all a remounted screen reads. End-to-end stays a device check.
    @Test func suspendedRestoreKeepsDraftAndEndsOnProfilePage() async {
        let session = OnboardingSession()
        session.currentPage = 1
        session.userName = "Ada Lovelace"
        session.nameFromApple = true
        session.appleUserID = "apple-123"
        session.profileImageData = Data([0x1, 0x2])
        session.selectedCategories = ["tech"]

        let gate = RestoreGate()
        let restore = Task {
            await session.runAppleRestore { await gate.wait() } saveDraftAfterAdoption: { _, _ in }
        }
        await gate.waitUntilSuspended()

        // Mid-restore, the screen shows the probe overlay on the profile page.
        #expect(session.isProbingReturningUser)
        #expect(session.currentPage == 1)

        gate.resume(with: .continueAsNewUser)
        await restore.value

        #expect(!session.isProbingReturningUser)
        #expect(session.currentPage == 1)
        #expect(session.userName == "Ada Lovelace")
        #expect(session.nameFromApple)
        #expect(session.appleUserID == "apple-123")
        #expect(session.profileImageData == Data([0x1, 0x2]))
        #expect(session.selectedCategories == ["tech"])
        #expect(session.welcomeBackMessage == nil)
        #expect(!session.skipCategorySeeding)
    }

    @Test func adoptedRestoreSkipsSeedingAndWelcomesBack() async {
        let session = OnboardingSession()
        session.currentPage = 1
        session.userName = "Ada"
        session.profileImageData = Data([0x7])
        var savedDraft: (String, Data?)?

        await session.runAppleRestore { .adoptedReturningUser } saveDraftAfterAdoption: { name, imageData in
            savedDraft = (name, imageData)
        }

        // Adoption ends onboarding before the finish screen: the typed draft
        // must be handed over for saving here.
        #expect(savedDraft?.0 == "Ada")
        #expect(savedDraft?.1 == Data([0x7]))
        #expect(session.skipCategorySeeding)
        #expect(session.welcomeBackMessage != nil)
        #expect(!session.isProbingReturningUser)
    }

    @Test func failedLinkSurfacesTheErrorOnTheSession() async {
        let session = OnboardingSession()
        session.appleSignInError = "old"

        var savedDraft = false
        await session.runAppleRestore { .linkFailed("Keychain locked") } saveDraftAfterAdoption: { _, _ in
            savedDraft = true
        }

        #expect(!savedDraft)

        #expect(session.appleSignInError == "Keychain locked")
        #expect(!session.isProbingReturningUser)
        #expect(session.welcomeBackMessage == nil)
    }

    @Test func splashPlaysOnlyForTheLaunchContainer() {
        #expect(ContentView.showsLaunchSplash(containerGeneration: 0))
        #expect(!ContentView.showsLaunchSplash(containerGeneration: 1))
        #expect(!ContentView.showsLaunchSplash(containerGeneration: 5))
    }
}

/// Holds a restore suspended until the test releases it, standing in for the
/// window in which the sync activation remounts the onboarding views.
@MainActor
private final class RestoreGate {
    private var continuation: CheckedContinuation<ReturningUserLinkCoordinator.Outcome, Never>?
    private var suspendedWaiters: [CheckedContinuation<Void, Never>] = []

    nonisolated deinit { }

    func wait() async -> ReturningUserLinkCoordinator.Outcome {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            suspendedWaiters.forEach { $0.resume() }
            suspendedWaiters.removeAll()
        }
    }

    func waitUntilSuspended() async {
        guard continuation == nil else { return }
        await withCheckedContinuation { suspendedWaiters.append($0) }
    }

    func resume(with outcome: ReturningUserLinkCoordinator.Outcome) {
        continuation?.resume(returning: outcome)
        continuation = nil
    }
}
