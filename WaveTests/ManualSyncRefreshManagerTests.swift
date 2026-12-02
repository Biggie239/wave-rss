import Testing
import Foundation
@testable import Wave

@MainActor
struct ManualSyncRefreshManagerTests {
    private enum TestError: Error {
        case forced
    }

    @Test func runBlocksWithoutAppleLink() async {
        let manager = ManualSyncRefreshManager(
            timeoutNanoseconds: 50_000_000,
            pollingNanoseconds: 5_000_000,
            availabilityRetryDelayNanoseconds: 5_000_000
        )

        let result = await manager.run(
            hasAppleLink: false,
            isICloudSyncEnabled: true,
            isRestartPending: false,
            refreshICloudStatus: { },
            isICloudAvailable: { true },
            currentCounts: { (0, 0) }
        )

        #expect(result == .blockedNoAppleLink)
    }

    @Test func runBlocksWhenRestartIsPending() async {
        let manager = ManualSyncRefreshManager()

        let result = await manager.run(
            hasAppleLink: true,
            isICloudSyncEnabled: true,
            isRestartPending: true,
            refreshICloudStatus: { },
            isICloudAvailable: { true },
            currentCounts: { (0, 0) }
        )

        #expect(result == .blockedRestartPending)
    }

    @Test func runBlocksWhenICloudIsUnavailable() async {
        let manager = ManualSyncRefreshManager(
            timeoutNanoseconds: 50_000_000,
            pollingNanoseconds: 5_000_000,
            availabilityRetryDelayNanoseconds: 1_000_000
        )

        let result = await manager.run(
            hasAppleLink: true,
            isICloudSyncEnabled: true,
            isRestartPending: false,
            refreshICloudStatus: { },
            isICloudAvailable: { false },
            currentCounts: { (0, 0) }
        )

        #expect(result == .blockedICloudUnavailable)
    }

    @Test func runReturnsTriggeredWhenLocalDataExists() async {
        let manager = ManualSyncRefreshManager(
            timeoutNanoseconds: 50_000_000,
            pollingNanoseconds: 5_000_000,
            availabilityRetryDelayNanoseconds: 1_000_000
        )

        let result = await manager.run(
            hasAppleLink: true,
            isICloudSyncEnabled: true,
            isRestartPending: false,
            refreshICloudStatus: { },
            isICloudAvailable: { true },
            currentCounts: { (1, 0) }
        )

        #expect(result == .triggered)
    }

    @Test func runReturnsRestoredFromCloudWhenDataArrives() async {
        let manager = ManualSyncRefreshManager(
            timeoutNanoseconds: 200_000_000,
            pollingNanoseconds: 10_000_000,
            availabilityRetryDelayNanoseconds: 1_000_000
        )

        var feedCount = 0

        let populationTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000)
            feedCount = 2
        }

        let result = await manager.run(
            hasAppleLink: true,
            isICloudSyncEnabled: true,
            isRestartPending: false,
            refreshICloudStatus: { },
            isICloudAvailable: { true },
            currentCounts: { (feedCount, 0) }
        )
        await populationTask.value

        #expect(result == .restoredFromCloud)
    }

    @Test func runReturnsNoRemoteDataYetOnTimeout() async {
        let manager = ManualSyncRefreshManager(
            timeoutNanoseconds: 20_000_000,
            pollingNanoseconds: 5_000_000,
            availabilityRetryDelayNanoseconds: 1_000_000
        )

        let result = await manager.run(
            hasAppleLink: true,
            isICloudSyncEnabled: true,
            isRestartPending: false,
            refreshICloudStatus: { },
            isICloudAvailable: { true },
            currentCounts: { (0, 0) }
        )

        #expect(result == .noRemoteDataYet)
    }

    @Test func runReturnsFailedWhenRefreshThrows() async {
        let manager = ManualSyncRefreshManager(
            timeoutNanoseconds: 20_000_000,
            pollingNanoseconds: 5_000_000,
            availabilityRetryDelayNanoseconds: 1_000_000
        )

        let result = await manager.run(
            hasAppleLink: true,
            isICloudSyncEnabled: true,
            isRestartPending: false,
            refreshICloudStatus: { throw TestError.forced },
            isICloudAvailable: { true },
            currentCounts: { (0, 0) }
        )

        #expect(result == .failed)
    }
}
