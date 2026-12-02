import Foundation
import SwiftData

/// CloudKit-synced profile card (name + avatar) keyed by Apple User ID.
/// Lives in the `WaveCloud` store alongside `RSSFeed` / `Folder`.
/// Local `User` remains the on-device source for prefs and onboarding;
/// this model is mirrored into `User` via `ProfileSyncService`.
///
/// CloudKit constraints: every property has a default; no relationships
/// across store boundaries — identity is `appleUserID` text only.
@Model
final class SyncedProfile {
    var id: UUID = UUID()
    /// Sign in with Apple user identifier. Empty only as CloudKit default;
    /// writers always set a non-empty value.
    var appleUserID: String = ""
    var displayName: String?
    /// Last meaningful name write (never placeholder pushes).
    var nameUpdatedAt: Date = Date(timeIntervalSince1970: 0)
    /// JPEG bytes; external storage keeps large blobs out of the record payload.
    @Attribute(.externalStorage) var profileImageData: Data?
    var imageUpdatedAt: Date = Date(timeIntervalSince1970: 0)
    /// Distinguishes “user cleared avatar” from “never set”.
    var imageCleared: Bool = false
    var updatedAt: Date = Date()

    init(appleUserID: String) {
        self.id = UUID()
        self.appleUserID = appleUserID
        self.updatedAt = Date()
    }
}
