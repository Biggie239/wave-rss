import Foundation
import SwiftData
// `Array.move(fromOffsets:toOffset:)` lives in SwiftUI even though
// it acts on plain arrays. Importing it here keeps the call site
// natural; `FolderService` itself has no SwiftUI types in its API.
import SwiftUI

/// Folder + feed-ordering CRUD, extracted from `FeedManager` as the
/// first incremental step of the audit's recommended `FeedManager`
/// modularisation. Keeps a narrow surface — no networking, no
/// extraction, no badge updates — so it can be unit-tested in
/// isolation against an in-memory `ModelContext`.
///
/// `FeedManager` continues to forward its public folder API to this
/// service so existing call sites in views don't need to change.
@MainActor
final class FolderService {
    private let modelContext: ModelContext

    init(modelContext: ModelContext) {
        self.modelContext = modelContext
    }

    // Workaround for Swift 6.x + iOS 26.4 runtime bug where implicit
    // isolated deinit on `@MainActor` classes crashes in
    // `swift_task_deinitOnExecutorImpl` with libmalloc abort during
    // XCTest tearDown. Opting the deinit out of MainActor isolation
    // skips the actor hop entirely. Empty body is intentional — the
    // synthesized property releases still run after.
    nonisolated deinit { }

    // MARK: - Folder CRUD

    func createFolder(name: String, colorHex: String) throws -> Folder {
        let folder = Folder(name: name, colorHex: colorHex)
        modelContext.insert(folder)
        try modelContext.save()
        return folder
    }

    func updateFolder(_ folder: Folder, name: String, colorHex: String) throws {
        folder.name = name
        folder.colorHex = colorHex
        try modelContext.save()
    }

    func deleteFolder(_ folder: Folder) throws {
        modelContext.delete(folder)
        try modelContext.save()
    }

    // MARK: - Feed ↔ folder assignment

    func assignFeedToFolder(_ feed: RSSFeed, folder: Folder?) throws {
        // Leaving a folder: park at the end of the unfoldered Feeds list so the
        // feed remains findable and does not collide with sibling sortOrders (F-014).
        if folder == nil, feed.folder != nil {
            let allFeeds = try modelContext.fetch(FetchDescriptor<RSSFeed>())
            let unfoldered = allFeeds.filter { $0.folder == nil && $0.id != feed.id }
            feed.sortOrder = (unfoldered.map(\.sortOrder).max() ?? -1) + 1
        }
        feed.folder = folder
        try modelContext.save()
    }

    // MARK: - Reordering

    /// Reorder a feed relative to another feed within a list of feeds.
    /// Updates `sortOrder` for all affected feeds and persists.
    func reorderFeed(
        _ draggedFeed: RSSFeed,
        relativeTo targetFeed: RSSFeed,
        within feedList: [RSSFeed]
    ) throws {
        let sorted = feedList.sorted { $0.sortOrder < $1.sortOrder }

        guard let fromIndex = sorted.firstIndex(where: { $0.id == draggedFeed.id }),
              let toIndex = sorted.firstIndex(where: { $0.id == targetFeed.id }) else {
            return
        }

        var updated = sorted
        let moved = updated.remove(at: fromIndex)
        updated.insert(moved, at: toIndex)

        for (index, feed) in updated.enumerated() {
            feed.sortOrder = index
        }

        try modelContext.save()
    }

    /// Reorder folders by updating their `sortOrder` values.
    func reorderFolders(
        from source: IndexSet,
        to destination: Int,
        within folderList: [Folder]
    ) throws {
        var sorted = folderList.sorted { $0.sortOrder < $1.sortOrder }
        sorted.move(fromOffsets: source, toOffset: destination)

        for (index, folder) in sorted.enumerated() {
            folder.sortOrder = index
        }

        try modelContext.save()
    }

    /// Reorder feeds within a folder (or any supplied list) by `sortOrder`.
    func reorderFeeds(
        from source: IndexSet,
        to destination: Int,
        within feedList: [RSSFeed]
    ) throws {
        var sorted = feedList.sorted { $0.sortOrder < $1.sortOrder }
        sorted.move(fromOffsets: source, toOffset: destination)

        for (index, feed) in sorted.enumerated() {
            feed.sortOrder = index
        }

        try modelContext.save()
    }
}
