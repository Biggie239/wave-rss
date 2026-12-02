import Testing
import Foundation
import SwiftData
@testable import Wave

/// Unit tests for `FolderService`, the first incremental extraction
/// from `FeedManager` per the audit's modularisation roadmap.
/// Demonstrates the testability win — these run against an in-memory
/// `ModelContext` with no networking, no parser, no badge updates,
/// no extraction pipeline. Same surface that `FeedManager` exposes
/// publicly is now individually verifiable.
@MainActor
struct FolderServiceTests {

    private func makeModelContext() throws -> ModelContext {
        let schema = Schema([RSSFeed.self, FeedLocalState.self, Article.self, Folder.self, User.self])
        let config = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(for: schema, configurations: [config])
        return ModelContext(container)
    }

    private func makeFeed(_ context: ModelContext, title: String, sortOrder: Int) -> RSSFeed {
        let feed = RSSFeed(title: title, url: URL(string: "https://example.com/\(title)")!)
        feed.sortOrder = sortOrder
        context.insert(feed)
        return feed
    }

    // MARK: - Folder CRUD

    @Test func createFolderPersistsAndReturnsModel() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)

        let folder = try service.createFolder(name: "Tech", colorHex: "#FF0000")

        #expect(folder.name == "Tech")
        #expect(folder.colorHex == "#FF0000")

        let stored = try context.fetch(FetchDescriptor<Folder>())
        #expect(stored.count == 1)
        #expect(stored.first?.id == folder.id)
    }

    @Test func updateFolderMutatesNameAndColor() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let folder = try service.createFolder(name: "Old", colorHex: "#000000")

        try service.updateFolder(folder, name: "New", colorHex: "#FFFFFF")

        #expect(folder.name == "New")
        #expect(folder.colorHex == "#FFFFFF")
    }

    @Test func deleteFolderRemovesFromStore() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let folder = try service.createFolder(name: "Doomed", colorHex: "#000000")

        try service.deleteFolder(folder)

        let remaining = try context.fetch(FetchDescriptor<Folder>())
        #expect(remaining.isEmpty)
    }

    @Test func folderColorMatchingNormalizesHashAndCase() {
        #expect(FolderColor.matching(hex: "ff9500") == .orange)
        #expect(FolderColor.matching(hex: "#34C759") == .green)
        #expect(FolderColor.matching(hex: " unknown ") == .blue)
    }

    @Test func folderColorMatchingRoundTripPreservesPaletteHex() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let folder = try service.createFolder(name: "News", colorHex: "#34c759")

        let matched = FolderColor.matching(hex: folder.colorHex)
        #expect(matched == .green)

        try service.updateFolder(folder, name: folder.name, colorHex: matched.hex)
        #expect(folder.colorHex.uppercased() == "34C759")
        #expect(FolderColor.matching(hex: folder.colorHex) == .green)
    }

    @Test func folderColorLightFillsUseDarkGlyph() {
        for color in [FolderColor.yellow, .teal, .green, .orange] {
            #expect(color.relativeLuminance > 0.40)
        }
        #expect(FolderColor.blue.relativeLuminance <= 0.40)
        #expect(FolderColor.red.relativeLuminance <= 0.40)
    }

    // MARK: - Feed ↔ folder assignment

    @Test func assignFeedToFolderSetsRelation() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let folder = try service.createFolder(name: "News", colorHex: "#000000")
        let feed = makeFeed(context, title: "Verge", sortOrder: 0)

        try service.assignFeedToFolder(feed, folder: folder)

        #expect(feed.folder?.id == folder.id)
    }

    @Test func assignFeedToFolderNilClearsRelation() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let folder = try service.createFolder(name: "News", colorHex: "#000000")
        let feed = makeFeed(context, title: "Verge", sortOrder: 0)
        try service.assignFeedToFolder(feed, folder: folder)

        try service.assignFeedToFolder(feed, folder: nil)

        #expect(feed.folder == nil)
    }

    @Test func assignFeedToFolderNilAppendsSortOrderAmongUnfoldered() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let folder = try service.createFolder(name: "News", colorHex: "#000000")
        let freeA = makeFeed(context, title: "Free A", sortOrder: 0)
        let freeB = makeFeed(context, title: "Free B", sortOrder: 1)
        let nested = makeFeed(context, title: "Nested", sortOrder: 0)
        try service.assignFeedToFolder(nested, folder: folder)

        try service.assignFeedToFolder(nested, folder: nil)

        #expect(nested.folder == nil)
        #expect(nested.sortOrder == 2)
        #expect(freeA.sortOrder == 0)
        #expect(freeB.sortOrder == 1)
    }

    // MARK: - Reordering

    @Test func reorderFeedRewritesSortOrderForAllSiblings() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let a = makeFeed(context, title: "A", sortOrder: 0)
        let b = makeFeed(context, title: "B", sortOrder: 1)
        let c = makeFeed(context, title: "C", sortOrder: 2)

        // Move C before A
        try service.reorderFeed(c, relativeTo: a, within: [a, b, c])

        #expect(c.sortOrder == 0)
        #expect(a.sortOrder == 1)
        #expect(b.sortOrder == 2)
    }

    @Test func reorderFeedNoOpWhenTargetMissing() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let a = makeFeed(context, title: "A", sortOrder: 0)
        let b = makeFeed(context, title: "B", sortOrder: 1)
        let orphan = makeFeed(context, title: "Orphan", sortOrder: 99)

        // `orphan` isn't in the supplied list — must early-return cleanly.
        try service.reorderFeed(orphan, relativeTo: a, within: [a, b])

        #expect(a.sortOrder == 0)
        #expect(b.sortOrder == 1)
        #expect(orphan.sortOrder == 99)
    }

    @Test func reorderFoldersRewritesSortOrder() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let f1 = try service.createFolder(name: "One", colorHex: "#000000")
        f1.sortOrder = 0
        let f2 = try service.createFolder(name: "Two", colorHex: "#000000")
        f2.sortOrder = 1
        let f3 = try service.createFolder(name: "Three", colorHex: "#000000")
        f3.sortOrder = 2
        try context.save()

        // Move "Three" to position 0
        try service.reorderFolders(from: IndexSet(integer: 2), to: 0, within: [f1, f2, f3])

        #expect(f3.sortOrder == 0)
        #expect(f1.sortOrder == 1)
        #expect(f2.sortOrder == 2)
    }

    @Test func reorderFeedsByIndexSetRewritesSortOrder() throws {
        let context = try makeModelContext()
        let service = FolderService(modelContext: context)
        let a = makeFeed(context, title: "A", sortOrder: 0)
        let b = makeFeed(context, title: "B", sortOrder: 1)
        let c = makeFeed(context, title: "C", sortOrder: 2)
        try context.save()

        try service.reorderFeeds(from: IndexSet(integer: 2), to: 0, within: [a, b, c])

        #expect(c.sortOrder == 0)
        #expect(a.sortOrder == 1)
        #expect(b.sortOrder == 2)
    }
}
