import Testing
import Foundation
import SwiftData
@testable import Wave

extension ProcessGlobalUserDefaultsTests {
@MainActor
struct AccountManagerTests {
    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self, ReadingProgress.self])
        let configuration = ModelConfiguration(
            "AccountManagerTests-\(UUID().uuidString)",
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        let modelContainer = try ModelContainer(for: schema, configurations: [configuration])
        return ModelContext(modelContainer)
    }

    @Test func loadOrCreatePrimaryUserCreatesUserOnFirstLaunch() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        let user = try manager.loadOrCreatePrimaryUser()
        let users = try context.fetch(FetchDescriptor<User>())

        #expect(users.count == 1)
        #expect(user.id == users.first?.id)
        #expect(users.first?.email == "guest@wave.local")
    }

    @Test func enforceSingleUserInvariantSelectsDeterministicPrimaryUser() {
        let olderDate = Date(timeIntervalSince1970: 100)
        let newerDate = Date(timeIntervalSince1970: 200)

        let userA = User(email: "a@example.com", displayName: "A")
        userA.createdAt = olderDate
        userA.id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!

        let userB = User(email: "b@example.com", displayName: "B")
        userB.createdAt = olderDate
        userB.id = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!

        let userC = User(email: "c@example.com", displayName: "C")
        userC.createdAt = newerDate
        userC.id = UUID(uuidString: "00000000-0000-0000-0000-000000000003")!

        let users = [userA, userB, userC]
        let primary = AccountManager.primaryUser(from: users)

        #expect(primary?.id == userB.id)
    }

    @Test func linkAppleActivatesSyncAndSetsRestartFlag() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        _ = try manager.loadOrCreatePrimaryUser()
        let linked = try manager.linkApple(userID: "apple-link-123", email: nil, fullName: nil)

        #expect(linked.appleUserID == "apple-link-123")
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.appleAccountLinked))
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }

    @Test func unlinkAppleDisablesSyncAndSetsRestartFlag() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        UserDefaults.standard.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        _ = try manager.loadOrCreatePrimaryUser()
        _ = try manager.linkApple(userID: "apple-link-123", email: nil, fullName: nil)
        context.insert(RSSFeed(title: "Stays", url: URL(string: "https://example.org/feed")!))
        try context.save()
        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        try manager.unlinkApple()

        // Signing out drops the Apple identity but keeps local data
        // (coverage formerly in the removed AuthenticationManager tests).
        #expect(try manager.loadPrimaryUser()?.appleUserID == nil)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).map(\.title) == ["Stays"])
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.appleAccountLinked) == false)
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }

    @Test func linkAppleRejectsEmptyUserID() throws {
        resetDefaults()
        defer { resetDefaults() }

        let manager = AccountManager(modelContext: try makeModelContext())

        #expect(throws: AuthError.invalidAppleUserID) {
            try manager.linkApple(userID: "  ", email: "user@example.com", fullName: nil)
        }
    }

    @Test func linkAppleRecognizesReturningUser() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        let guest = try manager.loadOrCreatePrimaryUser()
        var name = PersonNameComponents()
        name.givenName = "Ada"
        let first = try manager.linkApple(userID: "apple-returning", email: "a@example.com", fullName: name)
        // Apple sends name and email only on the first sign-in.
        let second = try manager.linkApple(userID: "apple-returning", email: nil, fullName: nil)

        #expect(guest.id == first.id)
        #expect(first.id == second.id)
        #expect(try context.fetch(FetchDescriptor<User>()).count == 1)
        #expect(second.appleUserID == "apple-returning")
        #expect(second.email == "a@example.com")
        #expect(second.displayName == "Ada")
    }

    @Test func linkAppleDoesNotOverwriteExistingName() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        let user = try manager.loadOrCreatePrimaryUser()
        user.displayName = "Custom Name"
        try context.save()

        let linked = try manager.linkApple(
            userID: "apple-user-999",
            email: nil,
            fullName: PersonNameComponents(givenName: "Apple", familyName: "Provided")
        )

        #expect(linked.id == user.id)
        #expect(linked.displayName == "Custom Name")
        #expect(linked.appleUserID == "apple-user-999")
    }

    @Test func enforceAppleLinkedSyncPolicyCorrectsLegacyDisabledSyncForLinkedUser() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        _ = try manager.loadOrCreatePrimaryUser()
        _ = try manager.linkApple(userID: "apple-legacy-001", email: nil, fullName: nil)

        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let changed = try manager.enforceAppleLinkedSyncPolicy()

        #expect(changed)
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.appleAccountLinked))
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }

    @Test func enforceAppleLinkedSyncPolicyCorrectsLegacyEnabledSyncForLocalUser() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        _ = try manager.loadOrCreatePrimaryUser()
        UserDefaults.standard.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        UserDefaults.standard.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let changed = try manager.enforceAppleLinkedSyncPolicy()

        #expect(changed)
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.appleAccountLinked) == false)
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }

    @Test func enforceAppleLinkedSyncPolicySkipsWhileICloudDeleteExportIsPending() throws {
        resetDefaults()
        defer { resetDefaults() }

        let context = try makeModelContext()
        let manager = AccountManager(modelContext: context)

        _ = try manager.loadOrCreatePrimaryUser()
        UserDefaults.standard.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        UserDefaults.standard.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)

        let changed = try manager.enforceAppleLinkedSyncPolicy()

        #expect(changed == false)
        #expect(UserDefaults.standard.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
    }

    nonisolated private func resetDefaults() {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.removeObject(forKey: Constants.UserDefaultsKeys.appleAccountLinked)
        defaults.removeObject(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)
        defaults.removeObject(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt)
        defaults.removeObject(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
        defaults.removeObject(forKey: Constants.UserDefaultsKeys.syncPolicyMigrationVersion)
    }
}
}
