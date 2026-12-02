import Testing
import Foundation
@testable import Wave

/// Pins down the data-safety contract for
/// `SyncMigrationManager.performStartupMigrationIfNeeded` after the
/// audit found the previous behaviour collapsed "fresh install" and
/// "needs migration" into the same code path because
/// `UserDefaults.integer(forKey:)` returns `0` for missing keys —
/// which silently triggered a destructive local reset on every
/// brand-new install or upgrade from a pre-marker build.
struct SyncMigrationManagerDataSafetyTests {

    private let suiteName = "wave.tests.\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() {
        defaults = UserDefaults(suiteName: suiteName)!
    }

    // MARK: - Fresh install / pre-marker build

    @Test func missingMarkerDoesNotTriggerReset() {
        var resetCallCount = 0
        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: { resetCallCount += 1 }
        )
        #expect(resetCallCount == 0)
    }

    @Test func missingMarkerWritesCurrentVersion() {
        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: {}
        )
        #expect(defaults.object(forKey: "syncArchitectureVersion") as? Int == 2)
    }

    // MARK: - Already-current marker

    @Test func currentMarkerIsNoOp() {
        defaults.set(2, forKey: "syncArchitectureVersion")
        var resetCallCount = 0
        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: { resetCallCount += 1 }
        )
        #expect(resetCallCount == 0)
    }

    @Test func futureMarkerIsNoOp() {
        defaults.set(99, forKey: "syncArchitectureVersion")
        var resetCallCount = 0
        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: { resetCallCount += 1 }
        )
        #expect(resetCallCount == 0)
    }

    // MARK: - Older marker

    @Test func olderMarkerBumpsVersionWithoutReset() {
        // Currently no production v1→v2 destructive step exists;
        // older marker should just be bumped without wiping data.
        defaults.set(1, forKey: "syncArchitectureVersion")
        var resetCallCount = 0
        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: false,
            performLocalReset: { resetCallCount += 1 }
        )
        #expect(resetCallCount == 0)
        #expect(defaults.object(forKey: "syncArchitectureVersion") as? Int == 2)
    }

    // MARK: - Test environment guard

    @Test func runningTestsBypassEverything() {
        // Even with an old marker, the migrator must skip when
        // running under XCTest so test fixtures aren't disturbed.
        defaults.set(1, forKey: "syncArchitectureVersion")
        var resetCallCount = 0
        SyncMigrationManager.performStartupMigrationIfNeeded(
            defaults: defaults,
            isRunningTests: true,
            performLocalReset: { resetCallCount += 1 }
        )
        #expect(resetCallCount == 0)
        #expect(defaults.object(forKey: "syncArchitectureVersion") as? Int == 1)
    }
}
