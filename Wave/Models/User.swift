import SwiftUI
import SwiftData

@Model
final class User {
    var id: UUID = UUID()
    var email: String = ""
    var displayName: String?
    var photoURL: String?
    var profileImageData: Data?
    var firebaseUID: String?
    var appleUserID: String?
    var hasCompletedOnboarding: Bool = false
    var createdAt: Date = Date()

    /// Last `SyncedProfile.nameUpdatedAt` applied to this local user (LWW anchor).
    var cloudNameAppliedAt: Date = Date(timeIntervalSince1970: 0)
    /// Last `SyncedProfile.imageUpdatedAt` applied to this local user (LWW anchor).
    var cloudImageAppliedAt: Date = Date(timeIntervalSince1970: 0)

    /// Name kept from the onboarding draft after a returning-user adoption,
    /// not yet confirmed by the person. Never pushed; any cloud name replaces it.
    var nameIsProvisional: Bool = false
    /// Photo kept from the onboarding draft after a returning-user adoption,
    /// not yet confirmed by the person. Never pushed; any cloud image or
    /// cleared state replaces it.
    var imageIsProvisional: Bool = false

    // User preferences
    var preferredTheme: String = "system"
    var accentColor: String = "007AFF"
    var fontSize: Double = 17.0

    init(email: String, displayName: String? = nil, firebaseUID: String? = nil) {
        self.id = UUID()
        self.email = email
        self.displayName = displayName
        self.firebaseUID = firebaseUID
        self.hasCompletedOnboarding = false
        self.createdAt = Date()
        self.preferredTheme = "system"
        self.accentColor = "007AFF"
        self.fontSize = 17.0
    }
}
