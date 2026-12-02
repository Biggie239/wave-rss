import Testing
import Foundation
@testable import Wave

@MainActor
struct OnboardingSyncActivationManagerTests {
    private enum TestError: Error {
        case forcedFailure
    }

    private final class FakeReloader: AppContainerReloading {
        enum Behavior {
            case success
            case failure
            case delayedSuccess(TimeInterval)
        }

        var behavior: Behavior = .success
        private(set) var reloadCount = 0

        func reloadForCurrentPolicy() throws {
            reloadCount += 1

            switch behavior {
            case .success:
                return
            case .failure:
                throw TestError.forcedFailure
            case .delayedSuccess(let seconds):
                Thread.sleep(forTimeInterval: seconds)
            }
        }
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "OnboardingSyncActivationManagerTests-\(UUID().uuidString)"
        // swiftlint:disable:next force_unwrapping
        return UserDefaults(suiteName: suiteName)!
    }

    @Test func activateIfNeededReturnsNotNeededWhenRestartFlagIsFalse() async {
        let defaults = makeDefaults()
        let manager = OnboardingSyncActivationManager(defaults: defaults)
        let reloader = FakeReloader()
        defaults.set(false, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let result = await manager.activateIfNeeded(reloader: reloader)

        #expect(result == .notNeeded)
        #expect(reloader.reloadCount == 0)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) == false)
    }

    @Test func activateIfNeededReturnsActivatedInSessionOnSuccessfulReload() async {
        let defaults = makeDefaults()
        let manager = OnboardingSyncActivationManager(defaults: defaults)
        let reloader = FakeReloader()
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let result = await manager.activateIfNeeded(reloader: reloader)

        #expect(result == .activatedInSession)
        #expect(reloader.reloadCount == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) == false)
    }

    @Test func activateIfNeededReturnsDeferredToNextLaunchOnReloadError() async {
        let defaults = makeDefaults()
        let manager = OnboardingSyncActivationManager(defaults: defaults)
        let reloader = FakeReloader()
        reloader.behavior = .failure
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let result = await manager.activateIfNeeded(reloader: reloader)

        #expect(result == .deferredToNextLaunch)
        #expect(reloader.reloadCount == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }

    @Test func activateIfNeededReturnsDeferredToNextLaunchOnTimeout() async {
        let defaults = makeDefaults()
        let manager = OnboardingSyncActivationManager(defaults: defaults)
        let reloader = FakeReloader()
        reloader.behavior = .delayedSuccess(0.05)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)

        let result = await manager.activateIfNeeded(
            reloader: reloader,
            timeoutNanoseconds: 1_000_000
        )

        #expect(result == .deferredToNextLaunch)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
    }
}
