import Foundation

// MARK: - Preferences Manager

/// Local preference store used by settings that previously relied on iCloud KVS.
@MainActor
@Observable
final class CloudPreferencesManager {
    static let shared = CloudPreferencesManager()

    private enum Keys {
        static let backgroundRefreshEnabled = Constants.UserDefaultsKeys.backgroundRefreshEnabled
        static let showUnreadBadge = Constants.UserDefaultsKeys.showUnreadBadge
    }

    var backgroundRefreshEnabled: Bool {
        didSet {
            guard backgroundRefreshEnabled != oldValue else { return }
            UserDefaults.standard.set(backgroundRefreshEnabled, forKey: Keys.backgroundRefreshEnabled)
            NotificationCenter.default.post(name: .backgroundRefreshPreferenceChanged, object: nil)
        }
    }

    var showUnreadBadge: Bool {
        didSet {
            guard showUnreadBadge != oldValue else { return }
            UserDefaults.standard.set(showUnreadBadge, forKey: Keys.showUnreadBadge)
            NotificationCenter.default.post(name: .badgePreferenceChanged, object: nil)
        }
    }

    private init() {
        self.backgroundRefreshEnabled = UserDefaults.standard.object(forKey: Keys.backgroundRefreshEnabled) as? Bool ?? true
        self.showUnreadBadge = UserDefaults.standard.object(forKey: Keys.showUnreadBadge) as? Bool ?? true
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl`. Empty body is intentional.
    nonisolated deinit { }

    /// Kept for compatibility with existing call sites.
    var isSyncEnabled: Bool {
        false
    }
}

extension Notification.Name {
    static let backgroundRefreshPreferenceChanged = Notification.Name("backgroundRefreshPreferenceChanged")
    static let badgePreferenceChanged = Notification.Name("badgePreferenceChanged")
}
