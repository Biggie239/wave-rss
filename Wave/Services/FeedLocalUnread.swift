import Foundation
import SwiftData

/// Canonical accessors for `FeedLocalState`. Safe from MainActor and
/// from `@ModelActor` stores — no UI, no `RSSFeed` mutation.
///
/// Persisted invariant: one row per `feedID` (`@Attribute(.unique)` on
/// the local store). Collapse of extra rows is unsaved-context hygiene
/// only — after `save()`, unique is authoritative and may keep a single
/// survivor rather than two persisted duplicates.
enum FeedLocalUnread {

    nonisolated static func count(for feedID: UUID, in context: ModelContext) -> Int {
        fetch(feedID, in: context)?.unreadCount ?? 0
    }

    @discardableResult
    nonisolated static func record(for feedID: UUID, in context: ModelContext) -> FeedLocalState {
        if let keeper = collapseDuplicates(fetchAll(feedID, in: context), in: context) {
            return keeper
        }
        let state = FeedLocalState(feedID: feedID, unreadCount: 0)
        context.insert(state)
        return state
    }

    nonisolated static func set(_ count: Int, for feedID: UUID, in context: ModelContext) {
        record(for: feedID, in: context).unreadCount = max(0, count)
    }

    nonisolated static func add(_ delta: Int, for feedID: UUID, in context: ModelContext) {
        let state = record(for: feedID, in: context)
        state.unreadCount = max(0, state.unreadCount + delta)
    }

    nonisolated static func resetAll(in context: ModelContext) throws {
        let states = try context.fetch(FetchDescriptor<FeedLocalState>())
        for state in states {
            state.unreadCount = 0
        }
    }

    nonisolated static func delete(for feedID: UUID, in context: ModelContext) {
        for state in fetchAll(feedID, in: context) {
            context.delete(state)
        }
    }

    nonisolated static func total(in context: ModelContext) -> Int {
        let states = (try? context.fetch(FetchDescriptor<FeedLocalState>())) ?? []
        return states.reduce(0) { $0 + $1.unreadCount }
    }

    nonisolated static func countsByFeedID(_ states: [FeedLocalState]) -> [UUID: Int] {
        Dictionary(states.map { ($0.feedID, $0.unreadCount) }, uniquingKeysWith: { _, last in last })
    }

    nonisolated static func folderSum(_ folder: Folder, counts: [UUID: Int]) -> Int {
        (folder.feeds ?? []).reduce(0) { $0 + (counts[$1.id] ?? 0) }
    }

    /// First launch after B-012: create a local row per feed from the
    /// actual unread `Article` count. Do not copy a CloudKit
    /// `RSSFeed.unreadCount` — that value may belong to another device.
    /// Collapse of extras is unsaved-context hygiene; unique is the
    /// persisted invariant for this new local type.
    nonisolated static func backfillMissing(in context: ModelContext) throws {
        let feeds = try context.fetch(FetchDescriptor<RSSFeed>())
        let states = (try? context.fetch(FetchDescriptor<FeedLocalState>())) ?? []
        var keeperByFeedID: [UUID: FeedLocalState] = [:]
        var didChange = false
        for (feedID, group) in Dictionary(grouping: states, by: \.feedID) {
            if group.count > 1 {
                didChange = true
            }
            if let keeper = collapseDuplicates(group, in: context) {
                keeperByFeedID[feedID] = keeper
            }
        }
        for feed in feeds where keeperByFeedID[feed.id] == nil {
            let feedID = feed.id
            let descriptor = FetchDescriptor<Article>(
                predicate: #Predicate<Article> { !$0.isRead && $0.feedID == feedID }
            )
            let count = (try? context.fetchCount(descriptor)) ?? 0
            context.insert(FeedLocalState(feedID: feedID, unreadCount: count))
            didChange = true
        }
        if didChange {
            try context.save()
        }
    }

    /// Keeps `max(unreadCount)` on the first row and deletes the rest.
    /// Callers must pass rows that are still visible in `context` —
    /// typically unsaved inserts. Unique may already have dropped
    /// extras after a prior `save()`.
    @discardableResult
    private nonisolated static func collapseDuplicates(
        _ states: [FeedLocalState],
        in context: ModelContext
    ) -> FeedLocalState? {
        guard let keeper = states.first else { return nil }
        for extra in states.dropFirst() {
            keeper.unreadCount = max(keeper.unreadCount, extra.unreadCount)
            context.delete(extra)
        }
        return keeper
    }

    private nonisolated static func fetch(_ feedID: UUID, in context: ModelContext) -> FeedLocalState? {
        fetchAll(feedID, in: context).first
    }

    private nonisolated static func fetchAll(_ feedID: UUID, in context: ModelContext) -> [FeedLocalState] {
        let descriptor = FetchDescriptor<FeedLocalState>(
            predicate: #Predicate<FeedLocalState> { $0.feedID == feedID }
        )
        return (try? context.fetch(descriptor)) ?? []
    }
}
