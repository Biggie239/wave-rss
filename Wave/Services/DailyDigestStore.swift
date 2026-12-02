import Foundation
import OSLog

/// Keeps the current edition and the chosen source across launches.
/// Plain `UserDefaults`: one small JSON value, local to the device.
struct DailyDigestStore {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var source: DailyDigestSource {
        get {
            guard let raw = defaults.string(forKey: Constants.UserDefaultsKeys.dailyDigestSource),
                  let folderID = UUID(uuidString: raw) else { return .all }
            return .folder(folderID)
        }
        nonmutating set {
            switch newValue {
            case .all:
                defaults.removeObject(forKey: Constants.UserDefaultsKeys.dailyDigestSource)
            case .folder(let id):
                defaults.set(id.uuidString, forKey: Constants.UserDefaultsKeys.dailyDigestSource)
            }
        }
    }

    func loadEdition() -> DailyDigestEdition? {
        guard let data = defaults.data(forKey: Constants.UserDefaultsKeys.dailyDigestEdition) else { return nil }
        do {
            return try JSONDecoder().decode(DailyDigestEdition.self, from: data)
        } catch {
            // An unreadable edition is rebuilt from the articles; nothing is lost.
            Logger.feed.error("Daily Digest edition could not be decoded: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func save(_ edition: DailyDigestEdition) {
        do {
            defaults.set(try JSONEncoder().encode(edition), forKey: Constants.UserDefaultsKeys.dailyDigestEdition)
        } catch {
            Logger.feed.error("Daily Digest edition could not be saved: \(error.localizedDescription, privacy: .public)")
        }
    }
}
