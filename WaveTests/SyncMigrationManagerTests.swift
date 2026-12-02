import Testing
import Foundation
@testable import Wave

struct SyncMigrationManagerTests {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "SyncMigrationManagerTests-\(UUID().uuidString)"
        // swiftlint:disable:next force_unwrapping
        return UserDefaults(suiteName: suiteName)!
    }

    @Test func startupMigrationDoesNotScheduleCloudCleanup() {
        let defaults = makeDefaults()
        var localResetCallCount = 0

        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: { localResetCallCount += 1 }
        )

        // Updated for the data-safety contract: a missing marker on
        // a fresh launch must NOT trigger the destructive reset.
        // The marker is just persisted so subsequent launches no-op.
        // See `SyncMigrationManagerDataSafetyTests` for the full
        // contract suite.
        #expect(localResetCallCount == 0)
        #expect(defaults.integer(forKey: "syncArchitectureVersion") > 0)
        #expect(defaults.object(forKey: "syncPendingCloudCleanup") == nil)
    }

    @Test func startupMigrationRunsOnlyOnceForStoredVersion() {
        let defaults = makeDefaults()
        var localResetCallCount = 0

        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: { localResetCallCount += 1 }
        )

        localResetCallCount = 0
        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: { localResetCallCount += 1 }
        )

        #expect(localResetCallCount == 0)
        #expect(defaults.object(forKey: "syncPendingCloudCleanup") == nil)
    }
}
