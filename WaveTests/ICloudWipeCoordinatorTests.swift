import Testing
import Foundation
import SwiftData
@testable import Wave

@MainActor
struct ICloudWipeCoordinatorTests {
    private let container: ModelContainer
    private let suiteName: String
    private let defaults: UserDefaults

    init() throws {
        let schema = Schema([
            RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self,
            ReadingProgress.self, ReadingProfile.self, ReadingStats.self,
            SyncedProfile.self
        ])
        let config = TestStores.configuration()
        container = try ModelContainer(for: schema, configurations: [config])
        suiteName = "com.buildingvibes.wave.tests.ICloudWipeCoordinator.\(UUID().uuidString)"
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

    @Test func refusesWhenSyncIsOff() async throws {
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        let context = ModelContext(container)
        context.insert(RSSFeed(title: "Keep", url: URL(string: "https://example.com/keep")!))
        try context.save()

        let outcome = try await ICloudWipeCoordinator.wipe(
            context: context,
            defaults: defaults,
            runtime: FakeRuntime(container: container),
            exportWaiter: ExplodingExportWaiter()
        )

        #expect(outcome == .refusedNotCloudKitBacked)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).count == 1)
    }

    @Test func refusesWhenRestartIsPending() async throws {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired)
        let context = ModelContext(container)
        context.insert(RSSFeed(title: "Keep", url: URL(string: "https://example.com/keep2")!))
        try context.save()

        let outcome = try await ICloudWipeCoordinator.wipe(
            context: context,
            defaults: defaults,
            runtime: FakeRuntime(container: container),
            exportWaiter: ExplodingExportWaiter()
        )

        #expect(outcome == .refusedNotCloudKitBacked)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).count == 1)
    }

    @Test func successfulExportDetachesAndClearsPendingFlag() async throws {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        let context = ModelContext(container)
        context.insert(RSSFeed(title: "Gone", url: URL(string: "https://example.com/gone")!))
        try context.save()
        let runtime = FakeRuntime(container: container)

        let outcome = try await ICloudWipeCoordinator.wipe(
            context: context,
            defaults: defaults,
            runtime: runtime,
            exportWaiter: StubExportWaiter(result: .succeeded)
        )

        #expect(outcome == .exportedAndDetached)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).count == 0)
        #expect(runtime.reloadCount == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) == false)
        #expect(defaults.object(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt) == nil)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired) == false)
    }

    @Test func timedOutExportKeepsSyncOnAndDoesNotClaimDone() async throws {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        let context = ModelContext(container)
        context.insert(RSSFeed(title: "Gone", url: URL(string: "https://example.com/timeout")!))
        try context.save()
        let runtime = FakeRuntime(container: container)

        let outcome = try await ICloudWipeCoordinator.wipe(
            context: context,
            defaults: defaults,
            runtime: runtime,
            exportWaiter: StubExportWaiter(result: .timedOut)
        )

        #expect(outcome == .exportStillPending)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).count == 0)
        #expect(runtime.reloadCount == 0)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync))
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport))
        #expect(defaults.object(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt) is Date)
    }

    @Test func emptyCloudSchemaStillWaitsBeforeDetach() async throws {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        let runtime = FakeRuntime(container: container)
        let waiter = RecordingExportWaiter(result: .succeeded)

        let outcome = try await ICloudWipeCoordinator.wipe(
            context: ModelContext(container),
            defaults: defaults,
            runtime: runtime,
            exportWaiter: waiter
        )

        #expect(outcome == .exportedAndDetached)
        #expect(waiter.startedAfter != nil)
        #expect(runtime.reloadCount == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) == false)
    }

    @Test func successfulExportWithFailedDetachAsksForRestart() async throws {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.useICloudSync)
        let context = ModelContext(container)
        context.insert(Folder(name: "News"))
        try context.save()
        let runtime = FakeRuntime(container: container)
        runtime.reloadError = TestError.forcedFailure

        let outcome = try await ICloudWipeCoordinator.wipe(
            context: context,
            defaults: defaults,
            runtime: runtime,
            exportWaiter: StubExportWaiter(result: .succeeded)
        )

        #expect(outcome == .exportedRestartRequired)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.syncPolicyRestartRequired))
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) == false)
        #expect(defaults.object(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt) == nil)
    }

    @Test func completePendingExportDetachesAfterLaterSuccess() async {
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        let runtime = FakeRuntime(container: container)

        await ICloudWipeCoordinator.completePendingExportIfNeeded(
            defaults: defaults,
            runtime: runtime,
            exportWaiter: StubExportWaiter(result: .succeeded)
        )

        #expect(runtime.reloadCount == 1)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport) == false)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
    }

    @Test func completePendingExportUsesPersistedWipeStartedAt() async {
        let wipeStartedAt = Date(timeIntervalSince1970: 1_700_000_000)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)
        defaults.set(wipeStartedAt, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt)
        let waiter = RecordingExportWaiter(result: .timedOut)

        await ICloudWipeCoordinator.completePendingExportIfNeeded(
            defaults: defaults,
            runtime: FakeRuntime(container: container),
            exportWaiter: waiter
        )

        #expect(waiter.startedAfter == wipeStartedAt)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport))
    }

    @Test func completePendingExportSkipsIsolatedLaunchWithoutTouchingMarkersOrRuntime() async {
        let wipeStartedAt = Date(timeIntervalSince1970: 1_700_000_000)
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport)
        defaults.set(wipeStartedAt, forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt)
        defaults.set(false, forKey: Constants.UserDefaultsKeys.useICloudSync)
        let runtime = FakeRuntime(container: container)

        await ICloudWipeCoordinator.completePendingExportIfNeeded(
            defaults: defaults,
            runtime: runtime,
            exportWaiter: ExplodingExportWaiter(),
            isIsolatedLaunch: true
        )

        #expect(runtime.reloadCount == 0)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExport))
        #expect(defaults.object(forKey: Constants.UserDefaultsKeys.pendingICloudDeleteExportStartedAt) as? Date == wipeStartedAt)
        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.useICloudSync) == false)
    }
}

nonisolated private struct StubExportWaiter: CloudKitExportWaiting {
    let result: CloudKitExportWaitResult

    func waitForCompletedExport(
        startedAfter: Date,
        timeoutNanoseconds: UInt64
    ) async -> CloudKitExportWaitResult {
        result
    }
}

nonisolated private struct ExplodingExportWaiter: CloudKitExportWaiting {
    func waitForCompletedExport(
        startedAfter: Date,
        timeoutNanoseconds: UInt64
    ) async -> CloudKitExportWaitResult {
        Issue.record("export waiter must not run when the wipe is refused")
        return .timedOut
    }
}

nonisolated private final class RecordingExportWaiter: CloudKitExportWaiting, @unchecked Sendable {
    let result: CloudKitExportWaitResult
    private(set) var startedAfter: Date?

    init(result: CloudKitExportWaitResult) {
        self.result = result
    }

    func waitForCompletedExport(
        startedAfter: Date,
        timeoutNanoseconds: UInt64
    ) async -> CloudKitExportWaitResult {
        self.startedAfter = startedAfter
        return result
    }
}
