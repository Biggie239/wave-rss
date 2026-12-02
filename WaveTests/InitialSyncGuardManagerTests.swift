import Testing
import Foundation
@testable import Wave

extension ProcessGlobalUserDefaultsTests {
@MainActor
final class InitialSyncGuardManagerTests {
    private let testAppleID = "apple-initial-guard-test-001"

    init() {
        resetGuardDefaults()
    }

    nonisolated deinit {
        resetGuardDefaults()
    }

    @Test func shouldRunGuardWhenLinkedSyncEnabledAndLocalDataEmpty() {
        let shouldRun = InitialSyncGuardManager.shouldRunGuard(
            appleUserID: testAppleID,
            isICloudSyncEnabled: true,
            feedsCount: 0,
            foldersCount: 0
        )

        #expect(shouldRun)
    }

    @Test func shouldNotRunGuardWhenSyncDisabled() {
        let shouldRun = InitialSyncGuardManager.shouldRunGuard(
            appleUserID: testAppleID,
            isICloudSyncEnabled: false,
            feedsCount: 0,
            foldersCount: 0
        )

        #expect(!shouldRun)
    }

    @Test func shouldNotRunGuardWithoutAppleUserID() {
        let shouldRun = InitialSyncGuardManager.shouldRunGuard(
            appleUserID: nil,
            isICloudSyncEnabled: true,
            feedsCount: 0,
            foldersCount: 0
        )

        #expect(!shouldRun)
    }

    @Test func shouldNotRunGuardWhenLocalFeedsAlreadyExist() {
        let shouldRun = InitialSyncGuardManager.shouldRunGuard(
            appleUserID: testAppleID,
            isICloudSyncEnabled: true,
            feedsCount: 1,
            foldersCount: 0
        )

        #expect(!shouldRun)
    }

    @Test func markGuardCompletedPreventsFutureRuns() {
        let completionKey = InitialSyncGuardManager.completionKey(for: testAppleID)
        #expect(!UserDefaults.standard.bool(forKey: completionKey))

        // Equivalent to the timeout completion path: guard ends and marks once.
        InitialSyncGuardManager.markGuardCompleted(appleUserID: testAppleID)

        #expect(UserDefaults.standard.bool(forKey: completionKey))

        let shouldRun = InitialSyncGuardManager.shouldRunGuard(
            appleUserID: testAppleID,
            isICloudSyncEnabled: true,
            feedsCount: 0,
            foldersCount: 0
        )
        #expect(!shouldRun)
    }

    @Test func guardCompletionIsScopedPerAppleUserID() {
        let userA = "apple-user-a"
        let userB = "apple-user-b"

        InitialSyncGuardManager.markGuardCompleted(appleUserID: userA)

        #expect(!InitialSyncGuardManager.shouldRunGuard(
                appleUserID: userA,
                isICloudSyncEnabled: true,
                feedsCount: 0,
                foldersCount: 0
            ))

        #expect(InitialSyncGuardManager.shouldRunGuard(
                appleUserID: userB,
                isICloudSyncEnabled: true,
                feedsCount: 0,
                foldersCount: 0
            ))
    }

    nonisolated private func resetGuardDefaults() {
        let defaults = UserDefaults.standard
        let keysToClear = defaults.dictionaryRepresentation().keys.filter {
            $0.hasPrefix(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix)
        }
        for key in keysToClear {
            defaults.removeObject(forKey: key)
        }
    }
}
}
