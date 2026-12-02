import Testing
import Foundation
import CloudKit
@testable import Wave

/// Die Tests ersetzen die iCloud-Abfrage durch eine Attrappe. Früher wartete
/// `monitorDetectsAvailability` bis zu zwei Sekunden auf den echten System-Dienst und fiel
/// unter Last ohne echten Fehler um (B-089).
struct ICloudSyncMonitorTests {
    @MainActor
    @Test func availableAccountMapsToAvailable() async {
        let monitor = ICloudSyncMonitor { _ in .available }

        await monitor.updateAvailability()

        #expect(monitor.syncStatus == .available)
        #expect(monitor.lastChecked != nil)
        #expect(monitor.lastSyncError == nil)
    }

    @MainActor
    @Test(arguments: [CKAccountStatus.noAccount, .restricted, .couldNotDetermine, .temporarilyUnavailable])
    func missingAccountMapsToUnavailable(status: CKAccountStatus) async {
        let monitor = ICloudSyncMonitor { _ in status }

        await monitor.updateAvailability()

        #expect(monitor.syncStatus == .unavailable)
    }

    @MainActor
    @Test func failedQueryMapsToFriendlyError() async {
        let monitor = ICloudSyncMonitor { _ in throw CKError(.networkUnavailable) }

        await monitor.updateAvailability()

        #expect(monitor.syncStatus == .error(monitor.getUserFriendlyMessage(for: CKError(.networkUnavailable))))
        #expect(monitor.lastSyncError != nil)
    }

    @MainActor
    @Test func queryUsesConfiguredContainer() async {
        let received = ReceivedIdentifier()
        let monitor = ICloudSyncMonitor { identifier in
            await received.set(identifier)
            return .available
        }

        await monitor.updateAvailability()

        #expect(await received.value == Constants.ICloud.containerIdentifier)
    }

    @MainActor
    @Test func containerIdentifierMatches() {
        let monitor = ICloudSyncMonitor { _ in .available }
        #expect(monitor.containerIdentifier == Constants.ICloud.containerIdentifier)
    }
}

private actor ReceivedIdentifier {
    private(set) var value: String?
    func set(_ newValue: String) { value = newValue }
}
