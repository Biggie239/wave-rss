import Foundation
import SwiftData

/// SwiftData stores for unit tests, each in its own file.
///
/// Not `isStoredInMemoryOnly`: every in-memory store shares Core Data's
/// `/dev/null` address, and two of them in use on different threads at the
/// same time can abort the whole test process inside Core Data (B-105).
/// Stores with their own file do not interfere. Sync stays off: a file store
/// with CloudKit would talk to iCloud from a test.
nonisolated enum TestStores {
    private static let root = FileManager.default.temporaryDirectory
        .appending(path: "WaveTestStores", directoryHint: .isDirectory)

    private static let ownerFileName = "owner.pid"

    /// This process's folder, marked with its process number so later runs
    /// can tell when it is finished.
    private static let runDirectory: URL = {
        removeFinishedRuns(in: root)
        let directory = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data(String(getpid()).utf8).write(to: directory.appending(path: ownerFileName))
        return directory
    }()

    /// Removes the folders of test runs that have ended. Only folders this
    /// helper made count: a UUID name and a readable process number inside.
    /// Anything else stays, and so does every folder whose process may still
    /// run, including this one. Links never count: not as the root, not as a
    /// run folder, not as the number file, so nothing outside is reached.
    static func removeFinishedRuns(
        in root: URL,
        isRunning: (pid_t) -> Bool = processMayBeRunning
    ) {
        let fileManager = FileManager.default
        guard itemType(at: root) == .typeDirectory else { return }
        let entries = (try? fileManager.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for entry in entries {
            let ownerFile = entry.appending(path: ownerFileName)
            guard UUID(uuidString: entry.lastPathComponent) != nil,
                  itemType(at: entry) == .typeDirectory,
                  itemType(at: ownerFile) == .typeRegular,
                  let owner = try? String(contentsOf: ownerFile, encoding: .utf8),
                  let pid = pid_t(owner),
                  pid > 0,
                  pid != getpid(),
                  !isRunning(pid)
            else { continue }
            try? fileManager.removeItem(at: entry)
        }
    }

    /// The item's own type, without following a link (`lstat`).
    private static func itemType(at url: URL) -> FileAttributeType? {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path(percentEncoded: false))
        return attributes?[.type] as? FileAttributeType
    }

    /// False only when the process surely no longer exists. A reused number
    /// keeps a folder longer, never deletes a live one.
    static func processMayBeRunning(_ pid: pid_t) -> Bool {
        kill(pid, 0) == 0 || errno != ESRCH
    }

    /// A new, empty folder, for code that opens stores by folder.
    static func newDirectory() -> URL {
        let directory = runDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    /// A store of its own, without CloudKit.
    static func configuration(_ name: String? = nil, schema: Schema? = nil) -> ModelConfiguration {
        ModelConfiguration(
            name,
            schema: schema,
            url: runDirectory.appending(path: "\(UUID().uuidString).store"),
            cloudKitDatabase: .none
        )
    }
}
