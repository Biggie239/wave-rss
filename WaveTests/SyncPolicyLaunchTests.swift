import Testing
import Foundation
@testable import Wave

@MainActor
struct SyncPolicyLaunchTests {
    private let suiteName: String
    private let defaults: UserDefaults

    init() {
        suiteName = "com.buildingvibes.wave.tests.SyncPolicyLaunch.\(UUID().uuidString)"
        UserDefaults().removePersistentDomain(forName: suiteName)
        defaults = UserDefaults(suiteName: suiteName)!
    }

    @Test func pendingWipeForcesSyncOffBeforeContainer() {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe)

        SyncPolicyLaunch.prepareDefaultsBeforeContainer(defaults: defaults)

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
    }

    @Test func explicitUnlinkMirrorForcesSyncOffWithoutPendingWipe() {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(false, forKey: Constants.UserDefaultsKeys.appleAccountLinked)

        SyncPolicyLaunch.prepareDefaultsBeforeContainer(defaults: defaults)

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
    }

    @Test func missingAppleLinkMirrorLeavesSyncOnForICloudWipeExport() {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        SyncPolicyLaunch.prepareDefaultsBeforeContainer(defaults: defaults)

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
        #expect(defaults.object(forKey: Constants.UserDefaultsKeys.appleAccountLinked) == nil)
    }

    @Test func linkedMirrorDoesNotForceSyncOn() {
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.appleAccountLinked)

        SyncPolicyLaunch.prepareDefaultsBeforeContainer(defaults: defaults)

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
    }

    @Test func pendingICloudDeleteExportKeepsSyncOnDespiteUnlinkMirror() {
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(false, forKey: Constants.UserDefaultsKeys.appleAccountLinked)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)

        SyncPolicyLaunch.prepareDefaultsBeforeContainer(defaults: defaults)

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
    }

    @Test func pendingICloudDeleteExportWinsOverPendingLocalWipe() {
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)

        SyncPolicyLaunch.prepareDefaultsBeforeContainer(defaults: defaults)

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
    }

    @Test func reconcileClearsRestartWhenContainerMatchedPolicy() {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        SyncPolicyLaunch.reconcileRestartFlag(
            policyWasCorrectedAfterContainerBuild: false,
            defaults: defaults
        )

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) == false)
    }

    @Test func reconcileKeepsRestartWhenPolicyChangedAfterBuild() {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        SyncPolicyLaunch.reconcileRestartFlag(
            policyWasCorrectedAfterContainerBuild: true,
            defaults: defaults
        )

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }
}
