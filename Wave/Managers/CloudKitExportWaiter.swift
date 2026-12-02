import CoreData
import Foundation

nonisolated enum CloudKitExportWaitResult: Equatable, Sendable {
    case succeeded
    case failed
    case timedOut
}

nonisolated protocol CloudKitExportWaiting: Sendable {
    func waitForCompletedExport(
        startedAfter: Date,
        timeoutNanoseconds: UInt64
    ) async -> CloudKitExportWaitResult
}

/// Watches `NSPersistentCloudKitContainer` export events for a completed
/// cycle that started at or after `startedAfter`.
nonisolated struct PersistentCloudKitExportWaiter: CloudKitExportWaiting {
    nonisolated static let defaultTimeoutNanoseconds: UInt64 = 20_000_000_000

    func waitForCompletedExport(
        startedAfter: Date,
        timeoutNanoseconds: UInt64
    ) async -> CloudKitExportWaitResult {
        await withTaskGroup(of: CloudKitExportWaitResult.self) { group in
            group.addTask {
                let notifications = NotificationCenter.default.notifications(
                    named: NSPersistentCloudKitContainer.eventChangedNotification
                )
                for await notification in notifications {
                    guard let event = Self.event(from: notification) else { continue }
                    guard event.type == .export, event.endDate != nil else { continue }
                    // Small slack: CloudKit may timestamp the export just
                    // before our wipe `Date()` snapshot.
                    let earliest = startedAfter.addingTimeInterval(-2)
                    guard event.startDate >= earliest else { continue }
                    return event.succeeded ? .succeeded : .failed
                }
                return .timedOut
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: timeoutNanoseconds)
                return .timedOut
            }
            let first = await group.next() ?? .timedOut
            group.cancelAll()
            return first
        }
    }

    private static func event(from notification: Notification) -> NSPersistentCloudKitContainer.Event? {
        notification.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
            as? NSPersistentCloudKitContainer.Event
    }
}
