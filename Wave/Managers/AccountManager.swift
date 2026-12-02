import Foundation
import SwiftData

@MainActor
struct AccountManager {
    private let modelContext: ModelContext
    private let defaults: UserDefaults

    init(modelContext: ModelContext, defaults: UserDefaults = .standard) {
        self.modelContext = modelContext
        self.defaults = defaults
    }

    /// Deterministic primary-user selection:
    /// oldest createdAt, then lexicographically smallest UUID string.
    static func primaryUser(from users: [User]) -> User? {
        users.sorted { lhs, rhs in
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }.first
    }

    func loadPrimaryUser() throws -> User? {
        let users = try modelContext.fetch(FetchDescriptor<User>())
        return Self.primaryUser(from: users)
    }

    @discardableResult
    func loadOrCreatePrimaryUser() throws -> User {
        if let existing = try loadPrimaryUser() {
            return existing
        }

        let user = User(
            email: "guest@wave.local",
            displayName: "Reader",
            firebaseUID: nil
        )
        modelContext.insert(user)
        try modelContext.save()
        return user
    }

    /// Normalizes the current account state without deleting user rows.
    @discardableResult
    func enforceSingleUserInvariant() throws -> User {
        try loadOrCreatePrimaryUser()
    }

    @discardableResult
    func linkApple(userID: String, email: String?, fullName: PersonNameComponents?) throws -> User {
        let trimmedUserID = userID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUserID.isEmpty else {
            throw AuthError.invalidAppleUserID
        }

        let users = try modelContext.fetch(FetchDescriptor<User>())
        if let existingAppleUser = users.first(where: { $0.appleUserID == trimmedUserID }) {
            applyAppleUpdates(to: existingAppleUser, userID: trimmedUserID, email: email, fullName: fullName)
            try modelContext.save()
            applySyncPolicy(isEnabled: true)
            return existingAppleUser
        }

        let primaryUser = Self.primaryUser(from: users) ?? {
            let created = User(email: "guest@wave.local", displayName: "Reader", firebaseUID: nil)
            modelContext.insert(created)
            return created
        }()

        applyAppleUpdates(to: primaryUser, userID: trimmedUserID, email: email, fullName: fullName)
        try modelContext.save()
        applySyncPolicy(isEnabled: true)
        return primaryUser
    }

    func unlinkApple() throws {
        if let primaryUser = try loadPrimaryUser() {
            primaryUser.appleUserID = nil
            try modelContext.save()
        }
        applySyncPolicy(isEnabled: false)
    }

    /// Keeps iCloud sync policy aligned to Apple-link status.
    /// Returns true when a correction has been applied.
    @discardableResult
    func enforceAppleLinkedSyncPolicy() throws -> Bool {
        if defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) {
            return false
        }

        let isSyncEnabled = defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync)
        let appleUserID = try loadPrimaryUser()?.appleUserID?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasAppleLinkedIdentity = !(appleUserID ?? "").isEmpty

        if !hasAppleLinkedIdentity && isSyncEnabled {
            applySyncPolicy(isEnabled: false)
            return true
        }

        if hasAppleLinkedIdentity && !isSyncEnabled {
            applySyncPolicy(isEnabled: true)
            return true
        }

        defaults.set(hasAppleLinkedIdentity, forKey: Constants.UserDefaultsKeys.appleAccountLinked)
        return false
    }

    func updateProfile(name: String?, imageData: Data?) throws {
        let user = try loadOrCreatePrimaryUser()

        if let name {
            let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            let newName = trimmedName.isEmpty ? nil : trimmedName
            // Saving a provisional name unchanged (Edit → Done) confirms
            // nothing; only a real change makes it the person's own name.
            if newName != user.displayName {
                user.displayName = newName
                user.nameIsProvisional = false
            }
        }

        if let imageData {
            user.imageIsProvisional = false
            // Downsample at the single write funnel — ProfileView (PhotosPicker)
            // and OnboardingViews both flow through here. Avoids storing
            // multi-MB camera-roll blobs on a SwiftData @Model that gets read
            // from the main thread on every avatar render.
            user.profileImageData = ImageDownsampler.downsample(imageData)
        }

        try modelContext.save()
        try ProfileSyncService.pushFromLocalUser(user, in: modelContext)
    }

    func removeProfileImage() throws {
        let user = try loadOrCreatePrimaryUser()
        user.profileImageData = nil
        user.imageIsProvisional = false
        try modelContext.save()
        try ProfileSyncService.pushImageCleared(for: user, in: modelContext)
    }

    private func applyAppleUpdates(
        to user: User,
        userID: String,
        email: String?,
        fullName: PersonNameComponents?
    ) {
        user.appleUserID = userID
        if let email, !email.isEmpty {
            user.email = email
        }
        if let fullName {
            let formattedName = fullName.formatted()
            let existingName = user.displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let hasOnlyPlaceholderName = existingName.isEmpty || existingName == "Reader" || existingName == "Guest"
            if !formattedName.isEmpty && hasOnlyPlaceholderName {
                user.displayName = formattedName
            }
        }
    }

    private func applySyncPolicy(isEnabled: Bool) {
        defaults.set(isEnabled, forKey: Constants.UserDefaultsKeys.appleAccountLinked)
        let currentValue = defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync)
        guard currentValue != isEnabled else { return }

        defaults.set(isEnabled, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
    }
}

enum AuthError: LocalizedError, Equatable {
    case invalidAppleUserID

    var errorDescription: String? {
        switch self {
        case .invalidAppleUserID: return "Unable to verify Apple ID"
        }
    }
}
