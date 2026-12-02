import Foundation
import SwiftData

/// Mirrors a slim cloud profile card (`SyncedProfile`) to/from the local
/// `User`. Write rules (F-003):
/// - Never push placeholders (`Reader` / `Guest` / empty) or empty images.
/// - Last-write-wins per field group via cloud timestamps vs local anchors.
/// - `imageCleared` is a first-class cleared state so deletes propagate.
@MainActor
enum ProfileSyncService {

    /// Names that must never be written to CloudKit.
    static let placeholderDisplayNames: Set<String> = ["Reader", "Guest"]

    /// Field stamp for an unconfirmed onboarding draft (see `User.nameIsProvisional`).
    /// Older than every real write (those use `Date()`), newer than the epoch
    /// default: the draft reaches iCloud at once, yet any real profile value
    /// still wins in pull and duplicate merge.
    static let provisionalStamp = Date(timeIntervalSince1970: 1)

    /// Hard ceiling after downsampling — CloudKit record safety margin.
    static let maxImageByteCount = 500_000

    static func isPlaceholderDisplayName(_ name: String?) -> Bool {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty { return true }
        return placeholderDisplayNames.contains(trimmed)
    }

    // MARK: - Push (local → cloud)

    /// Pushes non-placeholder profile fields from `user` into the cloud card.
    /// Confirmed fields carry the current time. Provisional draft fields only
    /// fill a card slot that is still undecided, stamped `provisionalStamp`
    /// so a real value (from any device) always beats them.
    /// No-op when the user is not Apple-linked.
    static func pushFromLocalUser(_ user: User, in context: ModelContext) throws {
        guard let appleID = normalizedAppleUserID(user.appleUserID) else { return }

        let hasName = !isPlaceholderDisplayName(user.displayName)
        let hasImage = !(user.profileImageData?.isEmpty ?? true)
        guard hasName || hasImage else { return }

        let profile = try loadOrCreateProfile(appleUserID: appleID, in: context)
        var didChange = false
        let now = Date()

        if hasName {
            let name = user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if !user.nameIsProvisional {
                // A confirmed value also replaces a provisional card stamp
                // when the text already matches (e.g. another device's draft).
                if profile.displayName != name || profile.nameUpdatedAt == provisionalStamp {
                    profile.displayName = name
                    profile.nameUpdatedAt = now
                    user.cloudNameAppliedAt = now
                    didChange = true
                }
            } else if isPlaceholderDisplayName(profile.displayName) {
                profile.displayName = name
                profile.nameUpdatedAt = provisionalStamp
                didChange = true
            }
        }

        if hasImage, let data = user.profileImageData {
            let clamped = clampImageData(data)
            if !user.imageIsProvisional {
                if profile.profileImageData != clamped || profile.imageCleared
                    || profile.imageUpdatedAt == provisionalStamp {
                    profile.profileImageData = clamped
                    profile.imageCleared = false
                    profile.imageUpdatedAt = now
                    user.cloudImageAppliedAt = now
                    didChange = true
                }
            } else if isImageUndecided(profile) {
                profile.profileImageData = clamped
                profile.imageUpdatedAt = provisionalStamp
                didChange = true
            }
        }

        if didChange {
            profile.updatedAt = now
            try context.save()
        }
    }

    /// No bytes and no deliberate removal on the card.
    private static func isImageUndecided(_ profile: SyncedProfile) -> Bool {
        (profile.profileImageData?.isEmpty ?? true) && !profile.imageCleared
    }

    /// Records an explicit avatar removal so other devices clear theirs.
    static func pushImageCleared(for user: User, in context: ModelContext) throws {
        guard let appleID = normalizedAppleUserID(user.appleUserID) else { return }

        let profile = try loadOrCreateProfile(appleUserID: appleID, in: context)
        let now = Date()
        profile.profileImageData = nil
        profile.imageCleared = true
        profile.imageUpdatedAt = now
        profile.updatedAt = now
        user.cloudImageAppliedAt = now
        try context.save()
    }

    // MARK: - Pull (cloud → local)

    /// Applies the cloud card onto the local primary user when the cloud
    /// side is newer than the local LWW anchors, or local still holds placeholders.
    @discardableResult
    static func applyCloudToLocalIfNeeded(in context: ModelContext) throws -> Bool {
        let users = try context.fetch(FetchDescriptor<User>())
        guard let user = AccountManager.primaryUser(from: users),
              let appleID = normalizedAppleUserID(user.appleUserID) else {
            return false
        }

        guard let profile = try fetchProfile(appleUserID: appleID, in: context),
              profile.appleUserID == appleID else {
            return false
        }

        var didChange = false

        if let cloudName = profile.displayName, !isPlaceholderDisplayName(cloudName) {
            // A provisional card name (a draft, possibly this device's own
            // echo) fills a placeholder but never replaces a local value; a
            // real cloud name replaces a local provisional one at any stamp.
            let cloudIsProvisional = profile.nameUpdatedAt == provisionalStamp
            let localIsPlaceholder = isPlaceholderDisplayName(user.displayName)
            let shouldApply: Bool
            if cloudIsProvisional {
                // A draft only ever fills a placeholder, whatever the anchors.
                shouldApply = localIsPlaceholder
            } else {
                shouldApply = localIsPlaceholder || user.nameIsProvisional
                    || profile.nameUpdatedAt > user.cloudNameAppliedAt
            }
            if shouldApply {
                if user.displayName != cloudName {
                    user.displayName = cloudName
                    didChange = true
                }
                if user.nameIsProvisional != cloudIsProvisional {
                    user.nameIsProvisional = cloudIsProvisional
                    didChange = true
                }
                user.cloudNameAppliedAt = max(user.cloudNameAppliedAt, profile.nameUpdatedAt)
            }
        }

        let cloudImageIsProvisional = profile.imageUpdatedAt == provisionalStamp
        // A provisional local photo yields to any real decided cloud state,
        // whatever the timestamps (cards can carry the epoch default).
        if user.imageIsProvisional, !cloudImageIsProvisional, !isImageUndecided(profile) {
            user.profileImageData = profile.imageCleared ? nil : profile.profileImageData
            user.imageIsProvisional = false
            user.cloudImageAppliedAt = max(user.cloudImageAppliedAt, profile.imageUpdatedAt)
            didChange = true
        } else if user.imageIsProvisional {
            // Keep the local draft; a provisional card image is no better.
        } else if cloudImageIsProvisional, !(user.profileImageData?.isEmpty ?? true) {
            // A draft photo never replaces a real local photo, whatever the anchors.
        } else if profile.imageUpdatedAt > user.cloudImageAppliedAt {
            if cloudImageIsProvisional, !isImageUndecided(profile) {
                user.imageIsProvisional = true
            }
            if profile.imageCleared {
                if user.profileImageData != nil {
                    user.profileImageData = nil
                    didChange = true
                }
                user.cloudImageAppliedAt = profile.imageUpdatedAt
            } else if let cloudImage = profile.profileImageData, !cloudImage.isEmpty {
                if user.profileImageData != cloudImage {
                    user.profileImageData = cloudImage
                    didChange = true
                }
                user.cloudImageAppliedAt = profile.imageUpdatedAt
            }
            didChange = didChange || user.imageIsProvisional
        } else {
            // Returning-user first import: local empty, cloud has bytes,
            // timestamps both still at distantPast / equal anchors.
            let localEmpty = user.profileImageData == nil || user.profileImageData?.isEmpty == true
            if localEmpty,
               !profile.imageCleared,
               let cloudImage = profile.profileImageData,
               !cloudImage.isEmpty {
                user.profileImageData = cloudImage
                user.cloudImageAppliedAt = max(profile.imageUpdatedAt, user.cloudImageAppliedAt)
                didChange = true
            }
        }

        if didChange {
            try context.save()
        }
        return didChange
    }

    /// Whether a cloud profile card with a usable name or non-empty image exists.
    /// `imageCleared` alone is not “remote life” — it must not trigger returning-user adopt.
    static func hasUsableCloudProfile(appleUserID: String?, in context: ModelContext) throws -> Bool {
        guard let appleID = normalizedAppleUserID(appleUserID),
              let profile = try fetchProfile(appleUserID: appleID, in: context) else {
            return false
        }
        if let name = profile.displayName, !isPlaceholderDisplayName(name) {
            return true
        }
        if let data = profile.profileImageData, !data.isEmpty {
            return true
        }
        return false
    }

    // MARK: - Helpers

    static func normalizedAppleUserID(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func loadOrCreateProfile(appleUserID: String, in context: ModelContext) throws -> SyncedProfile {
        if let existing = try fetchProfile(appleUserID: appleUserID, in: context) {
            return existing
        }
        let created = SyncedProfile(appleUserID: appleUserID)
        context.insert(created)
        return created
    }

    /// Returns the canonical card for `appleUserID`, merging duplicates
    /// (CloudKit / concurrent create can leave more than one row).
    private static func fetchProfile(appleUserID: String, in context: ModelContext) throws -> SyncedProfile? {
        let descriptor = FetchDescriptor<SyncedProfile>(
            predicate: #Predicate { $0.appleUserID == appleUserID }
        )
        let matches = try context.fetch(descriptor)
        guard let first = matches.first else { return nil }
        guard matches.count > 1 else { return first }

        let keeper = matches.max { lhs, rhs in
            if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt < rhs.updatedAt }
            return lhs.id.uuidString < rhs.id.uuidString
        } ?? first

        for profile in matches where profile.id != keeper.id {
            mergeDuplicate(profile, into: keeper)
            context.delete(profile)
        }
        try context.save()
        return keeper
    }

    private static func mergeDuplicate(_ source: SyncedProfile, into keeper: SyncedProfile) {
        // A decided field fills an undecided one even at equal (epoch)
        // stamps: a partial card from a single-field edit must not erase the
        // other field of an older card it meets. Newer decided values still win.
        // A provisional draft field counts as undecided against a real one.
        let sourceNameIsReal = source.nameUpdatedAt != provisionalStamp
        let keeperNameUndecided = isPlaceholderDisplayName(keeper.displayName)
            || (keeper.nameUpdatedAt == provisionalStamp && sourceNameIsReal)
        // ...and never beats a real one, even when its stamp is newer than
        // a real card's epoch default.
        let sourceNameNewer = source.nameUpdatedAt > keeper.nameUpdatedAt
            && (sourceNameIsReal || isPlaceholderDisplayName(keeper.displayName))
        if let name = source.displayName,
           !isPlaceholderDisplayName(name),
           sourceNameNewer || keeperNameUndecided {
            keeper.displayName = name
            keeper.nameUpdatedAt = keeperNameUndecided
                ? source.nameUpdatedAt
                : max(keeper.nameUpdatedAt, source.nameUpdatedAt)
        }
        let sourceImageIsReal = source.imageUpdatedAt != provisionalStamp
        let keeperImageUndecided = isImageUndecided(keeper)
            || (keeper.imageUpdatedAt == provisionalStamp && sourceImageIsReal)
        if keeperImageUndecided, !isImageUndecided(source), source.imageUpdatedAt <= keeper.imageUpdatedAt {
            keeper.profileImageData = source.profileImageData
            keeper.imageCleared = source.imageCleared
            keeper.imageUpdatedAt = source.imageUpdatedAt
        } else if source.imageUpdatedAt > keeper.imageUpdatedAt,
                  sourceImageIsReal || isImageUndecided(keeper) {
            keeper.profileImageData = source.profileImageData
            keeper.imageCleared = source.imageCleared
            keeper.imageUpdatedAt = source.imageUpdatedAt
        }
        keeper.updatedAt = max(keeper.updatedAt, source.updatedAt)
    }

    private static func clampImageData(_ data: Data) -> Data {
        let downsampled = ImageDownsampler.downsample(data)
        if downsampled.count <= maxImageByteCount {
            return downsampled
        }
        return ImageDownsampler.downsample(downsampled, maxPixelSize: 384, compressionQuality: 0.65)
    }
}
