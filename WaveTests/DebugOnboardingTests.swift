#if DEBUG
import Foundation
import SwiftData
import Testing
@testable import Wave

@MainActor
struct DebugOnboardingTests {
    private func makeContext() throws -> ModelContext {
        let schema = Schema([User.self])
        let configuration = TestStores.configuration(
            "Tests-DebugOnboarding-\(UUID().uuidString)",
            schema: schema
        )
        return ModelContext(try ModelContainer(for: schema, configurations: [configuration]))
    }

    private func withDefaults(syncEnabled: Bool, body: (UserDefaults) throws -> Void) throws {
        let suiteName = "com.buildingvibes.wave.tests.DebugOnboarding.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(syncEnabled, forKey: Constants.UserDefaultsKeys.useICloudSync)
        try body(defaults)
    }

    @Test func refusesWhileICloudSyncIsEnabled() throws {
        let context = try makeContext()
        try withDefaults(syncEnabled: true) { defaults in
            let outcome = DebugOnboarding.completeAsGuest(
                displayName: DemoSeeder.demoDisplayName,
                defaults: defaults,
                in: context
            )
            #expect(outcome == .refusedSyncEnabled)
            let userCount = try context.fetchCount(FetchDescriptor<User>())
            #expect(userCount == 0)
        }
    }

    @Test func completesAsLocalGuestAndIsIdempotent() throws {
        let context = try makeContext()
        try withDefaults(syncEnabled: false) { defaults in
            let first = DebugOnboarding.completeAsGuest(
                displayName: DemoSeeder.demoDisplayName,
                defaults: defaults,
                in: context
            )
            #expect(first == .completed)

            let user = try #require(try AccountManager(modelContext: context).loadPrimaryUser())
            #expect(user.hasCompletedOnboarding)
            #expect(user.displayName == DemoSeeder.demoDisplayName)
            #expect(user.appleUserID == nil)

            // A rename in the app survives another launch.
            user.displayName = "Grace"
            try context.save()

            let second = DebugOnboarding.completeAsGuest(
                displayName: DemoSeeder.demoDisplayName,
                defaults: defaults,
                in: context
            )
            #expect(second == .completed)
            let userCount = try context.fetchCount(FetchDescriptor<User>())
            #expect(userCount == 1)
            #expect(user.displayName == "Grace")
        }
    }

    @Test func keepsExistingUnfinishedProfile() throws {
        let context = try makeContext()
        let existing = User(email: "guest@wave.local", displayName: "Grace", firebaseUID: nil)
        existing.profileImageData = Data([1, 2, 3])
        existing.appleUserID = "apple-123"
        existing.nameIsProvisional = true
        context.insert(existing)
        try context.save()

        try withDefaults(syncEnabled: false) { defaults in
            let outcome = DebugOnboarding.completeAsGuest(
                displayName: UITestLaunchOptions.guestDisplayName,
                defaults: defaults,
                in: context
            )
            #expect(outcome == .completed)
            let userCount = try context.fetchCount(FetchDescriptor<User>())
            #expect(userCount == 1)
            #expect(existing.hasCompletedOnboarding)
            #expect(existing.displayName == "Grace")
            #expect(existing.profileImageData == Data([1, 2, 3]))
            #expect(existing.appleUserID == "apple-123")
            #expect(existing.nameIsProvisional)
        }
    }
}
#endif
