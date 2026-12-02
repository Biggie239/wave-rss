import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct AppleUnlinkCoordinatorTests {
    private let container: ModelContainer
    private let suiteName: String
    private let defaults: UserDefaults

    init() throws {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        container = try ModelContainer(for: schema, configurations: [config])
        suiteName = "com.buildingvibes.wave.tests.AppleUnlinkCoordinator.\(UUID().uuidString)"
        UserDefaults().removePersistentDomain(forName: suiteName)
        defaults = UserDefaults(suiteName: suiteName)!
    }

    private final class FakeRuntime: AppContainerProviding {
        var modelContainer: ModelContainer
        var reloadError: Error?
        var reloadCount = 0

        init(container: ModelContainer) {
            self.modelContainer = container
        }

        nonisolated deinit { }

        func reloadForCurrentPolicy() throws {
            reloadCount += 1
            if let reloadError {
                throw reloadError
            }
        }
    }

    private enum TestError: Error {
        case forcedFailure
    }

    @Test func unlinkReloadsLocalOnlyContainerAndClearsRestart() throws {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let context = ModelContext(container)
        let manager = AccountManager(modelContext: context, defaults: defaults)
        _ = try manager.loadOrCreatePrimaryUser()
        _ = try manager.linkApple(userID: "apple-unlink-1", email: nil, fullName: nil)
        defaults.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let runtime = FakeRuntime(container: container)
        let outcome = try AppleUnlinkCoordinator.unlink(
            using: manager,
            defaults: defaults,
            runtime: runtime
        )

        #expect(outcome == .switchedToLocalOnly)
        #expect(runtime.reloadCount == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.appleAccountLinked) == false)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) == false)
    }

    @Test func unlinkKeepsRestartFlagWhenReloadFails() throws {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)

        let context = ModelContext(container)
        let manager = AccountManager(modelContext: context, defaults: defaults)
        _ = try manager.loadOrCreatePrimaryUser()
        _ = try manager.linkApple(userID: "apple-unlink-2", email: nil, fullName: nil)

        let runtime = FakeRuntime(container: container)
        runtime.reloadError = TestError.forcedFailure

        let outcome = try AppleUnlinkCoordinator.unlink(
            using: manager,
            defaults: defaults,
            runtime: runtime
        )

        #expect(outcome == .restartRequired)
        #expect(runtime.reloadCount == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }
}
