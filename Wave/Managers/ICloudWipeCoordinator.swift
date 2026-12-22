import Foundation
import SwiftData

/// Settings “Alles inkl. iCloud löschen”: wipe only on a CloudKit-backed
/// live container, wait for delete export, then detach.
@MainActor
enum ICloudWipeCoordinator {
    enum Outcome: Equatable {
        /// Deletes exported; live container is now local-only.
        case exportedAndDetached
        /// Deletes exported; detach reload failed — next launch is local.
        case exportedRestartRequired
        /// Local rows are gone; CloudKit export has not finished. Sync stays on.
        case exportStillPending
        /// Live container is not a CloudKit stack (sync off or restart pending).
        case refusedNotCloudKitBacked
    }

    static func isCloudKitBackedLiveContainer(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync)
            && defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) == false
    }

    static func wipe(
        context: ModelContext,
        defaults: UserDefaults = .standard,
        runtime: AppContainerProviding,
        exportWaiter: any CloudKitExportWaiting = PersistentCloudKitExportWaiter(),
        timeoutNanoseconds: UInt64 = PersistentCloudKitExportWaiter.defaultTimeoutNanoseconds
    ) async throws -> Outcome {
        guard isCloudKitBackedLiveContainer(defaults: defaults) else {
            return .refusedNotCloudKitBacked
        }

        let wipeStartedAt = Date()
        try DataResetManager.wipeAllContent(in: context)

        Constants.UserDefaultsKeys.clearForLocalReset(defaults)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)
        defaults.set(wipeStartedAt, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt)

        let waitResult = await exportWaiter.waitForCompletedExport(
            startedAfter: wipeStartedAt,
            timeoutNanoseconds: timeoutNanoseconds
        )
        switch waitResult {
        case .succeeded:
            return try finishSuccessfulExport(defaults: defaults, runtime: runtime)
        case .failed, .timedOut:
            return .exportStillPending
        }
    }

    /// Next-launch / multi-window follow-up: if a wipe already ran, wait for
    /// the outstanding export and then detach CloudKit.
    static func completePendingExportIfNeeded(
        defaults: UserDefaults = .standard,
        runtime: AppContainerProviding,
        exportWaiter: any CloudKitExportWaiting = PersistentCloudKitExportWaiter(),
        timeoutNanoseconds: UInt64 = PersistentCloudKitExportWaiter.defaultTimeoutNanoseconds,
        isIsolatedLaunch: Bool? = nil
    ) async {
        let isolated: Bool
        if let isIsolatedLaunch {
            isolated = isIsolatedLaunch
        } else {
            #if DEBUG
            isolated = UITestLaunchOptions.isIsolatedInMemoryLaunch()
            #else
            isolated = false
            #endif
        }
        guard !isolated else { return }
        guard defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) else {
            return
        }
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let waitResult = await exportWaiter.waitForCompletedExport(
            startedAfter: pendingWipeStartedAfter(defaults: defaults),
            timeoutNanoseconds: timeoutNanoseconds
        )
        guard waitResult == .succeeded else { return }
        _ = try? finishSuccessfulExport(defaults: defaults, runtime: runtime)
    }

    private static func finishSuccessfulExport(
        defaults: UserDefaults,
        runtime: AppContainerProviding
    ) throws -> Outcome {
        defaults.set(false, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)
        defaults.removeObject(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt)
        do {
            try DataResetManager.ensureLocalOnlyContainer(defaults: defaults, runtime: runtime)
            defaults.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
            return .exportedAndDetached
        } catch {
            defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
            return .exportedRestartRequired
        }
    }

    private static func pendingWipeStartedAfter(defaults: UserDefaults) -> Date {
        defaults.object(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt) as? Date
            ?? .distantPast
    }
}
