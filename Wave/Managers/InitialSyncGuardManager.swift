import Foundation

@MainActor
enum InitialSyncGuardManager {
    static func shouldRunGuard(
        appleUserID: String?,
        isICloudSyncEnabled: Bool,
        feedsCount: Int,
        foldersCount: Int
    ) -> Bool {
        guard isICloudSyncEnabled else { return false }
        guard let normalizedUserID = normalize(appleUserID) else { return false }
        guard feedsCount == 0, foldersCount == 0 else { return false }

        let completionKey = completionKey(for: normalizedUserID)
        return !UserDefaults.standard.bool(forKey: completionKey)
    }

    static func markGuardCompleted(appleUserID: String?) {
        guard let normalizedUserID = normalize(appleUserID) else { return }
        UserDefaults.standard.set(true, forKey: completionKey(for: normalizedUserID))
    }

    static func completionKey(for appleUserID: String) -> String {
        "\(Constants.UserDefaultsKeys.initialPullGuardCompletedPrefix).\(appleUserID)"
    }

    private static func normalize(_ appleUserID: String?) -> String? {
        guard let appleUserID else { return nil }
        let normalized = appleUserID.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalized.isEmpty ? nil : normalized
    }
}
