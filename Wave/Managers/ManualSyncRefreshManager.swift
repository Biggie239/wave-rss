import Foundation

enum ManualSyncRefreshResult: Equatable {
    case blockedNoAppleLink
    case blockedRestartPending
    case blockedICloudUnavailable
    case triggered
    case restoredFromCloud
    case noRemoteDataYet
    case failed
}

@MainActor
struct ManualSyncRefreshManager {
    private let timeoutNanoseconds: UInt64
    private let pollingNanoseconds: UInt64
    private let availabilityRetryDelayNanoseconds: UInt64

    init(
        timeoutNanoseconds: UInt64 = 8_000_000_000,
        pollingNanoseconds: UInt64 = 500_000_000,
        availabilityRetryDelayNanoseconds: UInt64 = 500_000_000
    ) {
        self.timeoutNanoseconds = timeoutNanoseconds
        self.pollingNanoseconds = pollingNanoseconds
        self.availabilityRetryDelayNanoseconds = availabilityRetryDelayNanoseconds
    }

    func run(
        hasAppleLink: Bool,
        isICloudSyncEnabled: Bool,
        isRestartPending: Bool,
        refreshICloudStatus: () throws -> Void,
        isICloudAvailable: () -> Bool,
        currentCounts: () -> (feeds: Int, folders: Int)
    ) async -> ManualSyncRefreshResult {
        guard hasAppleLink else { return .blockedNoAppleLink }
        guard !isRestartPending else { return .blockedRestartPending }
        guard isICloudSyncEnabled else { return .blockedRestartPending }

        do {
            try refreshICloudStatus()
        } catch {
            return .failed
        }

        if !isICloudAvailable() {
            try? await Task.sleep(nanoseconds: availabilityRetryDelayNanoseconds)
            guard isICloudAvailable() else { return .blockedICloudUnavailable }
        }

        let initialCounts = currentCounts()
        if initialCounts.feeds > 0 || initialCounts.folders > 0 {
            return .triggered
        }

        let deadline = DispatchTime.now().uptimeNanoseconds + timeoutNanoseconds
        while DispatchTime.now().uptimeNanoseconds < deadline {
            if Task.isCancelled {
                return .failed
            }

            let counts = currentCounts()
            if counts.feeds > 0 || counts.folders > 0 {
                return .restoredFromCloud
            }

            try? await Task.sleep(nanoseconds: pollingNanoseconds)
        }

        return .noRemoteDataYet
    }
}
