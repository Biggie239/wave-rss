import Testing
import Foundation
import CloudKit
@testable import Wave

struct ICloudErrorHandlingTests {
    @MainActor
    @Test func quotaExceededErrorParsing() {
        let monitor = ICloudSyncMonitor { _ in .available }

        let ckError = CKError(.quotaExceeded)
        let userMessage = monitor.getUserFriendlyMessage(for: ckError)

        #expect(userMessage.contains("storage") || userMessage.contains("iCloud"))
    }

    @MainActor
    @Test func networkErrorParsing() {
        let monitor = ICloudSyncMonitor { _ in .available }

        let ckError = CKError(.networkUnavailable)
        let userMessage = monitor.getUserFriendlyMessage(for: ckError)

        let normalized = userMessage.lowercased()
        #expect(normalized.contains("icloud") ||
            normalized.contains("network") ||
            normalized.contains("connection") ||
            normalized.contains("connect") ||
            normalized.contains("verbindung"))
    }
}
