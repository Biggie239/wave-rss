import Foundation
import SQLite3
import SwiftData
import Testing
@testable import Wave

/// B-077: an unreadable store must not crash every launch. Recovery only
/// acts on *provably corrupt* stores, and then never moves or deletes them:
/// it switches to a fresh file name and leaves the old file as the backup.
@MainActor
@Suite(.serialized)
struct StoreRecoveryTests {
    private let fileManager = FileManager.default
    private let epoch = Date(timeIntervalSince1970: 0)

    private func makeTemporaryDirectory() throws -> URL {
        let url = fileManager.temporaryDirectory.appending(path: "StoreRecoveryTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func makeDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "StoreRecoveryTests-\(UUID().uuidString)"))
    }

    private func write(_ text: String, to url: URL) throws {
        try Data(text.utf8).write(to: url)
    }

    /// A real, healthy pair of stores with one feed (cloud) and one reading
    /// progress row (local). Released in an autorelease pool so its SQLite
    /// connections close before the test inspects the files.
    private func makeHealthyStores(in directory: URL) throws {
        try autoreleasepool {
            let container = try ModelContainerFactory.makeModelContainer(storeDirectory: directory, storeNames: .original)
            let context = ModelContext(container)
            context.insert(RSSFeed(title: "Kept", url: URL(string: "https://example.org/feed")!))
            context.insert(ReadingProgress(articleID: UUID(), scrollPosition: 0.4))
            try context.save()
        }
    }

    private func corrupt(_ storeName: String, in directory: URL) throws {
        for suffix in ["", "-wal", "-shm"] {
            try? fileManager.removeItem(at: directory.appending(path: "\(storeName)\(suffix)"))
        }
        try write("not a database", to: directory.appending(path: storeName))
    }

    private func names(in directory: URL) throws -> [String] {
        try fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false)).sorted()
    }

    // MARK: - Decision

    @Test func decisionReplacesOnlyProvablyCorruptStores() {
        let local = URL(filePath: "/s/WaveLocal.store"), cloud = URL(filePath: "/s/WaveCloud.store")
        #expect(StoreRecovery.decide([(local, .healthy), (cloud, .corrupt)]) == .moveAside([cloud]))
        #expect(StoreRecovery.decide([(local, .corrupt), (cloud, .missing)]) == .moveAside([local]))
        #expect(StoreRecovery.decide([(local, .corrupt), (cloud, .corrupt)]) == .moveAside([local, cloud]))
        #expect(StoreRecovery.decide([(local, .corrupt), (cloud, .timedOut)]) == .moveAside([local]))
    }

    /// Full disk, failed migration, transient error, check out of time: no
    /// store is proven corrupt, so nothing may change.
    @Test func decisionRunsInMemoryWhenNothingIsProvablyCorrupt() {
        let local = URL(filePath: "/s/WaveLocal.store"), cloud = URL(filePath: "/s/WaveCloud.store")
        #expect(StoreRecovery.decide([(local, .healthy), (cloud, .healthy)]) == .runInMemory)
        #expect(StoreRecovery.decide([(local, .missing), (cloud, .missing)]) == .runInMemory)
        #expect(StoreRecovery.decide([(local, .timedOut), (cloud, .healthy)]) == .runInMemory)
    }

    /// Locked by data protection or an I/O error: even a corrupt partner
    /// must not trigger anything while one store cannot be checked.
    @Test func decisionStopsWhenAnyStoreCannotBeChecked() {
        let local = URL(filePath: "/s/WaveLocal.store"), cloud = URL(filePath: "/s/WaveCloud.store")
        #expect(StoreRecovery.decide([(local, .inaccessible(code: 14)), (cloud, .healthy)]) == .stopUntouched)
        #expect(StoreRecovery.decide([(local, .corrupt), (cloud, .inaccessible(code: 10))]) == .stopUntouched)
    }

    // MARK: - Health

    @Test func healthComesFromSQLite() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        try makeHealthyStores(in: directory)
        try write("not a database at all, just text", to: directory.appending(path: "Broken.store"))
        let locked = directory.appending(path: "Locked.store")
        try write("whatever", to: locked)
        try fileManager.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path(percentEncoded: false))
        defer { try? fileManager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: locked.path(percentEncoded: false)) }

        #expect(StoreRecovery.health(of: directory.appending(path: "WaveCloud.store")) == .healthy)
        #expect(StoreRecovery.health(of: directory.appending(path: "WaveLocal.store")) == .healthy)
        #expect(StoreRecovery.health(of: directory.appending(path: "Broken.store")) == .corrupt)
        #expect(StoreRecovery.health(of: directory.appending(path: "Missing.store")) == .missing)
        if case .inaccessible = StoreRecovery.health(of: locked) {} else {
            Issue.record("An unreadable file must count as inaccessible, never as corrupt")
        }
    }

    /// The integrity check has a time budget; running out is not corruption.
    @Test func checkOverBudgetTimesOutInsteadOfStalling() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        let url = directory.appending(path: "Big.store")
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path(percentEncoded: false), &db) == SQLITE_OK)
        sqlite3_exec(db, "CREATE TABLE t(a TEXT); BEGIN;", nil, nil, nil)
        for i in 0..<20_000 {
            sqlite3_exec(db, "INSERT INTO t VALUES('row \(i) with some padding text');", nil, nil, nil)
        }
        sqlite3_exec(db, "COMMIT;", nil, nil, nil)
        sqlite3_close(db)

        #expect(StoreRecovery.health(of: url, budget: .zero) == .timedOut)
        #expect(StoreRecovery.health(of: url) == .healthy)
    }

    // MARK: - Store names

    @Test func namesDefaultToTheOriginalFilesAndRoundTrip() throws {
        let defaults = try makeDefaults()
        #expect(StoreFileNames.current(in: defaults) == .original)

        let replaced = StoreFileNames.original.replacing(.local, now: epoch)
        replaced.save(to: defaults)

        #expect(StoreFileNames.current(in: defaults) == replaced)
        #expect(replaced.local.hasPrefix("WaveLocal-1970-01-01T"))
        #expect(replaced.cloud == "WaveCloud")
        #expect(replaced.retired == ["WaveLocal"])
    }

    /// Review P2: two replacements in the same second (or after a clock
    /// change) never produce the same name.
    @Test func replacementNamesNeverCollide() {
        let first = StoreFileNames.original.replacing(.local, now: epoch)
        let second = first.replacing(.local, now: epoch)
        #expect(first.local != second.local)
        #expect(second.retired == ["WaveLocal", first.local])
        #expect(!second.retired.contains(second.local))
    }

    /// Review P1: a pending local wipe must not be acknowledged against the
    /// in-memory last resort; the marker stays for a later disk launch.
    @Test func pendingWipeWaitsForAPersistentContainer() throws {
        let defaults = try makeDefaults()
        defaults.set(true, forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe)
        // The in-memory last resort is the subject here, so no `TestStores` (B-105).
        let container = try ModelContainerFactory.makeModelContainer(inMemory: true)

        DataResetManager.performPendingLocalWipeIfNeeded(container: container, defaults: defaults, isPersistentContainer: false)

        #expect(defaults.bool(forKey: Constants.UserDefaultsKeys.pendingLocalDataWipe))
    }

    /// Exact matching: the old `WaveLocal` never claims files of a fresh
    /// `WaveLocal-…` store.
    @Test func retiredItemsMatchExactlyOneStore() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        for name in ["WaveLocal.store", "WaveLocal.store-wal", "WaveLocal.store-shm", "WaveLocal-1970.store", "WaveLocal-1970.store-wal", "WaveCloud.store", "other.txt"] {
            try write(name, to: directory.appending(path: name))
        }
        try fileManager.createDirectory(at: directory.appending(path: ".WaveLocal_SUPPORT"), withIntermediateDirectories: true)
        try fileManager.createDirectory(at: directory.appending(path: ".WaveLocal-1970_SUPPORT"), withIntermediateDirectories: true)

        let items = try StoreRecovery.itemsBelonging(toStoreNamed: "WaveLocal", in: directory)

        #expect(items.map(\.lastPathComponent) == [".WaveLocal_SUPPORT", "WaveLocal.store", "WaveLocal.store-shm", "WaveLocal.store-wal"])
    }

    // MARK: - Launch recovery

    /// Review P1: a full disk or other non-corruption error must not change
    /// anything on disk or in the store names.
    @Test func healthyStoresAreLeftAloneOnAnOpenError() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory); ModelContainerFactory.setRunningInMemoryForTesting(false) }
        try makeHealthyStores(in: directory)
        let filesBefore = try names(in: directory)
        let defaults = try makeDefaults()

        _ = ModelContainerFactory.recoverUnreadableStore(
            after: CocoaError(.fileWriteOutOfSpace),
            storeDirectory: directory,
            defaults: defaults,
            now: epoch
        )

        #expect(try names(in: directory) == filesBefore)
        #expect(StoreFileNames.current(in: defaults) == .original)
        let reopened = ModelContext(try ModelContainerFactory.makeModelContainer(storeDirectory: directory, storeNames: .original))
        #expect(try reopened.fetch(FetchDescriptor<RSSFeed>()).map(\.title) == ["Kept"])
        #expect(ModelContainerFactory.isRunningInMemory)
        #expect(defaults.string(forKey: Constants.UserDefaultsKeys.storeRecoveryNotice) == nil)
    }

    /// Only the corrupt local store is replaced. It stays byte for byte in
    /// place as the backup; feeds in the healthy cloud store survive.
    @Test func corruptLocalStoreIsReplacedAndLeftInPlace() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        try makeHealthyStores(in: directory)
        try corrupt("WaveLocal.store", in: directory)
        let defaults = try makeDefaults()

        let container = ModelContainerFactory.recoverUnreadableStore(
            after: CocoaError(.fileReadCorruptFile),
            storeDirectory: directory,
            defaults: defaults,
            now: epoch
        )

        let context = ModelContext(container)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).map(\.title) == ["Kept"])
        #expect(try context.fetch(FetchDescriptor<ReadingProgress>()).isEmpty)
        #expect(try String(contentsOf: directory.appending(path: "WaveLocal.store"), encoding: .utf8) == "not a database")
        let names = StoreFileNames.current(in: defaults)
        #expect(names.local != "WaveLocal" && names.cloud == "WaveCloud" && names.retired == ["WaveLocal"])
        #expect(defaults.string(forKey: Constants.UserDefaultsKeys.storeRecoveryNotice) == StoreRecoveryOutcome.replaced.rawValue)
        #expect(!ModelContainerFactory.isRunningInMemory)
    }

    @Test func corruptCloudStoreIsReplacedAndLocalDataSurvives() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        try makeHealthyStores(in: directory)
        try corrupt("WaveCloud.store", in: directory)
        let defaults = try makeDefaults()

        let container = ModelContainerFactory.recoverUnreadableStore(
            after: CocoaError(.fileReadCorruptFile),
            storeDirectory: directory,
            defaults: defaults,
            now: epoch
        )

        let context = ModelContext(container)
        #expect(try context.fetch(FetchDescriptor<ReadingProgress>()).count == 1)
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).isEmpty)
        #expect(try String(contentsOf: directory.appending(path: "WaveCloud.store"), encoding: .utf8) == "not a database")
        #expect(StoreFileNames.current(in: defaults).retired == ["WaveCloud"])
    }

    /// The switch persists: later opens (reload, background task, next
    /// launch) use the fresh store, not the corrupt one.
    @Test func laterOpensUseTheFreshStore() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        try makeHealthyStores(in: directory)
        try corrupt("WaveLocal.store", in: directory)
        let defaults = try makeDefaults()
        try autoreleasepool {
            let container = ModelContainerFactory.recoverUnreadableStore(
                after: CocoaError(.fileReadCorruptFile),
                storeDirectory: directory,
                defaults: defaults,
                now: epoch
            )
            let context = ModelContext(container)
            context.insert(ReadingProgress(articleID: UUID(), scrollPosition: 0.7))
            try context.save()
        }

        let reopened = ModelContext(try ModelContainerFactory.makeModelContainer(
            storeDirectory: directory,
            storeNames: StoreFileNames.current(in: defaults)
        ))
        #expect(try reopened.fetch(FetchDescriptor<ReadingProgress>()).map(\.scrollPosition) == [0.7])
    }

    /// The notice is recorded with the switch, so it survives a fresh store
    /// that still fails to open (in-memory fallback).
    @Test func noticeSurvivesAFailedFreshOpen() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory); ModelContainerFactory.setRunningInMemoryForTesting(false) }
        try makeHealthyStores(in: directory)
        try corrupt("WaveLocal.store", in: directory)
        let defaults = try makeDefaults()

        _ = ModelContainerFactory.recoverUnreadableStore(
            after: CocoaError(.fileReadCorruptFile),
            storeDirectory: directory,
            defaults: defaults,
            now: epoch,
            openStore: { _ in throw CocoaError(.fileWriteOutOfSpace) }
        )

        #expect(ModelContainerFactory.isRunningInMemory)
        #expect(defaults.string(forKey: Constants.UserDefaultsKeys.storeRecoveryNotice) == StoreRecoveryOutcome.replaced.rawValue)
    }

    /// Review P2: once a real store opens again, the "cannot save" state ends.
    @Test func successfulReloadEndsInMemoryMode() throws {
        ModelContainerFactory.setRunningInMemoryForTesting(true)
        defer { ModelContainerFactory.setRunningInMemoryForTesting(false) }

        try ModelContainerFactory.reloadCurrent()

        #expect(!ModelContainerFactory.isRunningInMemory)
    }

    // MARK: - Delete all data

    /// User decision 2026-11-12: "delete all data" also removes the retired
    /// copies — and nothing else.
    @Test func wipeAllContentRemovesRetiredStoresOnly() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        for name in ["WaveLocal.store", "WaveLocal.store-wal", "WaveLocal-1970.store", "WaveCloud.store", "unrelated.txt"] {
            try write(name, to: directory.appending(path: name))
        }
        let defaults = try makeDefaults()
        StoreFileNames(local: "WaveLocal-1970", cloud: "WaveCloud", retired: ["WaveLocal"]).save(to: defaults)
        let context = ModelContext(try ModelContainerFactory.makeModelContainer(storeDirectory: TestStores.newDirectory()))

        try DataResetManager.wipeAllContent(in: context, storeDirectory: directory, defaults: defaults)

        #expect(try names(in: directory) == ["WaveCloud.store", "WaveLocal-1970.store", "unrelated.txt"])
        #expect(StoreFileNames.current(in: defaults).retired.isEmpty)
    }

    /// A retired name that is in use again is never deleted.
    @Test func retiredNameInUseIsNeverDeleted() throws {
        let directory = try makeTemporaryDirectory()
        defer { try? fileManager.removeItem(at: directory) }
        try write("live", to: directory.appending(path: "WaveCloud.store"))
        let defaults = try makeDefaults()
        StoreFileNames(local: "WaveLocal", cloud: "WaveCloud", retired: ["WaveCloud"]).save(to: defaults)

        try StoreRecovery.removeRetiredStores(in: directory, defaults: defaults)

        #expect(try names(in: directory) == ["WaveCloud.store"])
    }

    /// If the copies cannot be removed, the wipe fails before deleting any
    /// row and keeps the names for a retry.
    @Test func wipeFailsWithoutDeletingWhenRetiredStoresCannotBeRemoved() throws {
        let directory = try makeTemporaryDirectory()
        let support = directory.appending(path: ".WaveLocal_SUPPORT")
        defer {
            try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: support.path(percentEncoded: false))
            try? fileManager.removeItem(at: directory)
        }
        try fileManager.createDirectory(at: support, withIntermediateDirectories: true)
        try write("asset", to: support.appending(path: "blob"))
        try fileManager.setAttributes([.posixPermissions: 0o555], ofItemAtPath: support.path(percentEncoded: false))
        let defaults = try makeDefaults()
        StoreFileNames(local: "WaveLocal-1970", cloud: "WaveCloud", retired: ["WaveLocal"]).save(to: defaults)
        let context = ModelContext(try ModelContainerFactory.makeModelContainer(storeDirectory: TestStores.newDirectory()))
        context.insert(RSSFeed(title: "Still here", url: URL(string: "https://example.org/f")!))
        try context.save()

        #expect(throws: (any Error).self) {
            try DataResetManager.wipeAllContent(in: context, storeDirectory: directory, defaults: defaults)
        }
        #expect(try context.fetch(FetchDescriptor<RSSFeed>()).count == 1)
        #expect(StoreFileNames.current(in: defaults).retired == ["WaveLocal"])
    }
}
