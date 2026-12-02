import Foundation
import SQLite3

/// What a launch had to do because a store could not be opened (B-077).
nonisolated enum StoreRecoveryOutcome: String, Sendable {
    /// A provably corrupt store was replaced by a fresh one; the old file
    /// stays on the device. Persisted until the person has seen the notice.
    case replaced
}

/// Health of one SQLite store file, judged by SQLite itself rather than by
/// SwiftData's error (which looks the same for corruption, a full disk, a
/// failed migration or files locked by data protection).
nonisolated enum StoreHealth: Equatable, Sendable {
    case missing
    case healthy
    /// SQLite says the bytes are not a valid database (`SQLITE_NOTADB`,
    /// `SQLITE_CORRUPT`, or `quick_check` reports damage).
    case corrupt
    /// Could not be checked — locked, permission, I/O. Never treated as
    /// corrupt.
    case inaccessible(code: Int32)
    /// The check ran out of its time budget. Not proven corrupt.
    case timedOut
}

/// What launch recovery may do, decided only from store health.
nonisolated enum StoreRecoveryDecision: Equatable, Sendable {
    /// Replace exactly these (provably corrupt) stores with fresh files.
    case moveAside([URL])
    /// Cause unknown (e.g. full disk, failed migration): touch nothing,
    /// run this launch in memory, retry next launch.
    case runInMemory
    /// Files cannot even be checked — most likely data protection before
    /// the first unlock. Keep the old terminal behavior: no write may
    /// silently go to memory.
    case stopUntouched
}

/// Which files hold Wave's two stores (B-077).
///
/// Recovery never moves or deletes a corrupt store: it stays where it is as
/// the backup, and Wave switches to a fresh file name. A switch is a single
/// UserDefaults value, so there is no half-done state — if the write is
/// lost, the next launch finds the corrupt file again and simply switches
/// again.
nonisolated struct StoreFileNames: Codable, Equatable, Sendable {
    enum Store: Sendable { case local, cloud }

    /// File base names without `.store`.
    var local: String
    var cloud: String
    /// Earlier, corrupt stores that still sit on the device. "Delete all
    /// data" removes them.
    var retired: [String]

    static let original = StoreFileNames(local: "WaveLocal", cloud: "WaveCloud", retired: [])
    static let defaultsKey = "storeFileNames"

    static func current(in defaults: UserDefaults) -> StoreFileNames {
        guard let data = defaults.data(forKey: defaultsKey),
              let names = try? JSONDecoder().decode(StoreFileNames.self, from: data) else {
            return .original
        }
        return names
    }

    func save(to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: Self.defaultsKey)
    }

    func url(for store: Store, in directory: URL) -> URL {
        directory.appending(path: "\(store == .local ? local : cloud).store")
    }

    /// Fresh name for `store`; the old name is retired. Timestamp for
    /// readability plus a random suffix, so two replacements in the same
    /// second or after a clock change never reuse a name.
    func replacing(_ store: Store, now: Date, unique: String = UUID().uuidString.prefix(8).lowercased()) -> StoreFileNames {
        let stamp = now.formatted(
            .iso8601.year().month().day().dateSeparator(.dash)
                .time(includingFractionalSeconds: false).timeSeparator(.omitted)
        ) + "-" + unique
        var next = self
        switch store {
        case .local:
            next.retired.append(local)
            next.local = "WaveLocal-\(stamp)"
        case .cloud:
            next.retired.append(cloud)
            next.cloud = "WaveCloud-\(stamp)"
        }
        return next
    }
}

nonisolated enum StoreRecovery {

    // MARK: - Decision

    static func decide(_ stores: [(url: URL, health: StoreHealth)]) -> StoreRecoveryDecision {
        if stores.contains(where: { if case .inaccessible = $0.health { true } else { false } }) {
            return .stopUntouched
        }
        let corrupt = stores.filter { $0.health == .corrupt }.map(\.url)
        return corrupt.isEmpty ? .runInMemory : .moveAside(corrupt)
    }

    // MARK: - Health

    /// Upper bound for one store's check on the synchronous launch path.
    static let checkBudget: Duration = .seconds(2)

    /// Asks SQLite (read-only) whether the store is a valid database. The
    /// check aborts after `budget` (quick_check reads every page, so a large
    /// healthy store could otherwise stall launch).
    static func health(
        of storeURL: URL,
        budget: Duration = checkBudget,
        fileManager: FileManager = .default
    ) -> StoreHealth {
        guard fileManager.fileExists(atPath: storeURL.path(percentEncoded: false)) else { return .missing }

        var db: OpaquePointer?
        defer { sqlite3_close_v2(db) }
        let openCode = sqlite3_open_v2(storeURL.path(percentEncoded: false), &db, SQLITE_OPEN_READONLY, nil)
        guard openCode == SQLITE_OK else { return classify(openCode) }
        // Another connection may still be closing; busy is not corruption.
        sqlite3_busy_timeout(db, 1_000)

        let deadline = Deadline(instant: ContinuousClock.now.advanced(by: budget))
        let context = Unmanaged.passRetained(deadline)
        defer { context.release() }
        sqlite3_progress_handler(db, 1_000, { raw in
            guard let raw else { return 0 }
            let deadline = Unmanaged<Deadline>.fromOpaque(raw).takeUnretainedValue()
            return ContinuousClock.now >= deadline.instant ? 1 : 0
        }, context.toOpaque())

        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let prepareCode = sqlite3_prepare_v2(db, "PRAGMA quick_check(1)", -1, &statement, nil)
        guard prepareCode == SQLITE_OK else { return classify(prepareCode) }

        let stepCode = sqlite3_step(statement)
        guard stepCode == SQLITE_ROW else { return classify(stepCode) }
        guard let text = sqlite3_column_text(statement, 0) else { return .corrupt }
        return String(cString: text) == "ok" ? .healthy : .corrupt
    }

    private final class Deadline {
        let instant: ContinuousClock.Instant
        init(instant: ContinuousClock.Instant) { self.instant = instant }
    }

    private static func classify(_ code: Int32) -> StoreHealth {
        switch code & 0xFF {
        case SQLITE_NOTADB, SQLITE_CORRUPT: .corrupt
        case SQLITE_INTERRUPT: .timedOut
        default: .inaccessible(code: code)
        }
    }

    // MARK: - Removing retired stores

    /// Every item that belongs to the store file `baseName.store` in
    /// `directory`: the database, SQLite's `-wal`/`-shm` sidecars, external
    /// assets (`…store_*`) and Core Data's hidden `.<baseName>_SUPPORT`
    /// folder. Exact name match, so `WaveLocal` never matches
    /// `WaveLocal-2026…`.
    static func itemsBelonging(toStoreNamed baseName: String, in directory: URL, fileManager: FileManager = .default) throws -> [URL] {
        guard fileManager.fileExists(atPath: directory.path(percentEncoded: false)) else { return [] }
        let storeFileName = "\(baseName).store"
        let supportName = ".\(baseName)_SUPPORT"
        return try fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false))
            .filter { name in
                name == storeFileName || name == supportName
                    || name.hasPrefix(storeFileName + "-") || name.hasPrefix(storeFileName + "_")
            }
            .sorted()
            .map { directory.appending(path: $0) }
    }

    /// Removes the files of every retired (corrupt) store. Part of "delete
    /// all data" (user decision 2026-11-12). Throws on the first failure and
    /// keeps the not yet removed names listed, so a later wipe retries.
    static func removeRetiredStores(
        in directory: URL = .applicationSupportDirectory,
        defaults: UserDefaults = .standard,
        fileManager: FileManager = .default
    ) throws {
        var names = StoreFileNames.current(in: defaults)
        while let retired = names.retired.first {
            // Never touch a store that is in use, whatever the list says.
            let inUse = retired == names.local || retired == names.cloud
            for item in inUse ? [] : try itemsBelonging(toStoreNamed: retired, in: directory, fileManager: fileManager) {
                try fileManager.removeItem(at: item)
            }
            names.retired.removeFirst()
            names.save(to: defaults)
        }
    }
}
