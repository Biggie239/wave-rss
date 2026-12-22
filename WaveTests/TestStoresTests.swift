import Foundation
import Testing

/// The clean-up in `TestStores` deletes folders, so it must only take
/// finished runs of its own (B-105 review).
struct TestStoresTests {
    private let fileManager = FileManager.default

    private func makeRoot() throws -> URL {
        let root = fileManager.temporaryDirectory
            .appending(path: "TestStoresTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @discardableResult
    private func makeRun(in root: URL, owner: String?) throws -> URL {
        let folder = root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("store".utf8).write(to: folder.appending(path: "a.store"))
        if let owner {
            try Data(owner.utf8).write(to: folder.appending(path: "owner.pid"))
        }
        return folder
    }

    private func exists(_ url: URL) -> Bool {
        fileManager.fileExists(atPath: url.path(percentEncoded: false))
    }

    @Test func finishedRunIsRemoved() throws {
        let root = try makeRoot()
        defer { try? fileManager.removeItem(at: root) }
        let finished = try makeRun(in: root, owner: "4242")

        TestStores.removeFinishedRuns(in: root) { _ in false }

        #expect(!exists(finished))
    }

    @Test func runningRunStays() throws {
        let root = try makeRoot()
        defer { try? fileManager.removeItem(at: root) }
        let running = try makeRun(in: root, owner: "4242")

        TestStores.removeFinishedRuns(in: root) { $0 == 4242 }

        #expect(exists(running))
    }

    @Test func ownProcessStaysEvenIfReportedFinished() throws {
        let root = try makeRoot()
        defer { try? fileManager.removeItem(at: root) }
        let own = try makeRun(in: root, owner: String(getpid()))

        TestStores.removeFinishedRuns(in: root) { _ in false }

        #expect(exists(own))
    }

    @Test func foldersWithoutAClearOwnerStay() throws {
        let root = try makeRoot()
        defer { try? fileManager.removeItem(at: root) }
        let noMarker = try makeRun(in: root, owner: nil)
        let garbage = try makeRun(in: root, owner: "not a number")
        let zero = try makeRun(in: root, owner: "0")
        let foreignName = root.appending(path: "foreign", directoryHint: .isDirectory)
        try fileManager.createDirectory(at: foreignName, withIntermediateDirectories: true)
        try Data("4242".utf8).write(to: foreignName.appending(path: "owner.pid"))
        let uuidFile = root.appending(path: UUID().uuidString)
        try Data("4242".utf8).write(to: uuidFile)

        TestStores.removeFinishedRuns(in: root) { _ in false }

        for kept in [noMarker, garbage, zero, foreignName, uuidFile] {
            #expect(exists(kept))
        }
    }

    /// Review P2 (second round): a link anywhere on the way must not lead
    /// the clean-up to a folder outside.
    @Test func linkedRootIsNotFollowed() throws {
        let outside = try makeRoot()
        let base = try makeRoot()
        defer {
            try? fileManager.removeItem(at: base)
            try? fileManager.removeItem(at: outside)
        }
        let target = try makeRun(in: outside, owner: "4242")
        let linkedRoot = base.appending(path: "WaveTestStores")
        try fileManager.createSymbolicLink(at: linkedRoot, withDestinationURL: outside)

        TestStores.removeFinishedRuns(in: linkedRoot) { _ in false }

        #expect(exists(target))
        #expect(exists(target.appending(path: "a.store")))
    }

    @Test func linkedRunFolderIsNotFollowed() throws {
        let outside = try makeRoot()
        let root = try makeRoot()
        defer {
            try? fileManager.removeItem(at: root)
            try? fileManager.removeItem(at: outside)
        }
        let target = try makeRun(in: outside, owner: "4242")
        let link = root.appending(path: UUID().uuidString)
        try fileManager.createSymbolicLink(at: link, withDestinationURL: target)

        TestStores.removeFinishedRuns(in: root) { _ in false }

        #expect(exists(link))
        #expect(exists(target.appending(path: "a.store")))
    }

    @Test func linkedOwnerFileDoesNotCount() throws {
        let outside = try makeRoot()
        let root = try makeRoot()
        defer {
            try? fileManager.removeItem(at: root)
            try? fileManager.removeItem(at: outside)
        }
        let foreignOwner = outside.appending(path: "owner.pid")
        try Data("4242".utf8).write(to: foreignOwner)
        let run = try makeRun(in: root, owner: nil)
        try fileManager.createSymbolicLink(at: run.appending(path: "owner.pid"), withDestinationURL: foreignOwner)

        TestStores.removeFinishedRuns(in: root) { _ in false }

        #expect(exists(run.appending(path: "a.store")))
    }

    @Test func missingRootIsHarmless() {
        let root = fileManager.temporaryDirectory.appending(path: "absent-\(UUID().uuidString)")
        TestStores.removeFinishedRuns(in: root) { _ in false }
        #expect(!exists(root))
    }

    @Test func aProcessThatSurelyEndedIsReportedAsFinished() {
        #expect(!TestStores.processMayBeRunning(pid_t.max))
        #expect(TestStores.processMayBeRunning(getpid()))
    }
}
