import Foundation
import Observation
import CloudKit

@Observable
@MainActor
final class ICloudSyncMonitor {
    enum SyncStatus: Equatable {
        case checking
        case available
        case unavailable
        case accountChanged
        case error(String)
    }

    private(set) var syncStatus: SyncStatus = .checking
    private(set) var lastSyncError: String?
    private(set) var lastChecked: Date?
    let containerIdentifier = Constants.ICloud.containerIdentifier

    // Task is Sendable, safe to access from deinit for cancellation
    @ObservationIgnored
    @preconcurrency @MainActor
    private var notificationTask: Task<Void, Never>?

    /// Fragt den iCloud-Kontostatus für einen Container ab. Austauschbar, damit Tests nicht vom
    /// System-Dienst abhängen: dessen Antwort braucht unter Last mehrere Sekunden (B-089).
    typealias AccountStatusProvider = @Sendable (_ containerIdentifier: String) async throws -> CKAccountStatus

    @ObservationIgnored
    private let accountStatusProvider: AccountStatusProvider

    init(accountStatusProvider: @escaping AccountStatusProvider = ICloudSyncMonitor.liveAccountStatus) {
        self.accountStatusProvider = accountStatusProvider
        checkAvailability()
        startMonitoring()
    }

    nonisolated static func liveAccountStatus(_ containerIdentifier: String) async throws -> CKAccountStatus {
        try await CKContainer(identifier: containerIdentifier).accountStatus()
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Marking the deinit
    // `nonisolated` skips the actor hop. The body remains the same —
    // `Task.cancel()` is documented as Sendable-safe from any context.
    nonisolated deinit {
        notificationTask?.cancel()
    }

    func checkAvailability() {
        Task { [weak self] in
            await self?.updateAvailability()
        }
    }

    /// Fragt den Status ab und übernimmt ihn; kehrt erst danach zurück.
    func updateAvailability() async {
        do {
            let status = try await accountStatusProvider(containerIdentifier)
            applyAccountStatus(status, error: nil)
        } catch {
            applyAccountStatus(.couldNotDetermine, error: error)
        }
    }

    func refresh() {
        syncStatus = .checking
        checkAvailability()
    }

    func getUserFriendlyMessage(for error: Error) -> String {
        guard let ckError = error as? CKError else {
            return error.localizedDescription
        }

        switch ckError.code {
        case .quotaExceeded:
            return "iCloud-Speicher ist voll. Bitte gib Speicherplatz in Einstellungen > iCloud frei."
        case .networkUnavailable, .networkFailure:
            return "Keine Verbindung zu iCloud. Prüfe deine Internetverbindung."
        case .notAuthenticated:
            return "Nicht bei iCloud angemeldet. Melde dich in den Einstellungen mit deiner Apple-ID an."
        case .serviceUnavailable:
            return "iCloud ist vorübergehend nicht verfügbar. Versuche es später erneut."
        case .requestRateLimited:
            return "Zu viele Sync-Anfragen. Bitte warte einen Moment."
        default:
            return "iCloud-Sync-Fehler: \(ckError.localizedDescription)"
        }
    }

    private func startMonitoring() {
        notificationTask = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(
                named: Notification.Name.CKAccountChanged
            )
            for await _ in notifications {
                guard !Task.isCancelled else { break }
                await MainActor.run {
                    self?.handleAccountChange()
                }
            }
        }
    }

    private func handleAccountChange() {
        syncStatus = .accountChanged
        checkAvailability()
    }

    private func applyAccountStatus(_ status: CKAccountStatus, error: Error?) {
        if let error {
            syncStatus = .error(getUserFriendlyMessage(for: error))
            lastSyncError = error.localizedDescription
            lastChecked = Date()
            return
        }

        switch status {
        case .available:
            syncStatus = .available
        case .couldNotDetermine, .noAccount, .restricted, .temporarilyUnavailable:
            syncStatus = .unavailable
        @unknown default:
            syncStatus = .unavailable
        }
        lastChecked = Date()
    }
}
