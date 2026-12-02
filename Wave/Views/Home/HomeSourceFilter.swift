import Foundation

/// Source scope for the Home feed filter (Alle Feeds / Ordner / einzelner Feed).
nonisolated enum HomeSourceFilter: Equatable, Sendable {
    case all
    case feed(UUID)
    case folder(UUID)

    /// Visibility used by Home’s multi-feed / folder pagination path.
    /// - `.all`: orphans visible; feeds only if `showInHome`
    /// - `.folder`: orphans hidden; membership by `feedFolderID` (ignores `showInHome`)
    /// - `.feed`: exact feed match (Home still prefers a SwiftData predicate for this case)
    func isArticleVisible(
        articleFeedID: UUID?,
        feedShowInHome: Bool?,
        feedFolderID: UUID?
    ) -> Bool {
        switch self {
        case .all:
            guard articleFeedID != nil else { return true }
            return feedShowInHome ?? false
        case .feed(let id):
            return articleFeedID == id
        case .folder(let id):
            guard articleFeedID != nil else { return false }
            return feedFolderID == id
        }
    }

    /// Convenience for MainActor call sites that still hold `RSSFeed` instances.
    @MainActor
    func isArticleVisible(articleFeedID: UUID?, feed: RSSFeed?) -> Bool {
        isArticleVisible(
            articleFeedID: articleFeedID,
            feedShowInHome: feed.map(\.showInHome),
            feedFolderID: feed?.folder?.id
        )
    }

    /// Drop selections whose target vanished or whose folder has no feeds left.
    static func sanitized(
        _ filter: HomeSourceFilter,
        feedIDs: Set<UUID>,
        folderIDs: Set<UUID>,
        folderIDsWithFeeds: Set<UUID>
    ) -> HomeSourceFilter {
        switch filter {
        case .all:
            return .all
        case .feed(let id):
            return feedIDs.contains(id) ? filter : .all
        case .folder(let id):
            guard folderIDs.contains(id) else { return .all }
            guard folderIDsWithFeeds.contains(id) else { return .all }
            return filter
        }
    }

    /// MainActor convenience over SwiftData models.
    @MainActor
    static func sanitized(
        _ filter: HomeSourceFilter,
        feeds: [RSSFeed],
        folders: [Folder]
    ) -> HomeSourceFilter {
        sanitized(
            filter,
            feedIDs: Set(feeds.map(\.id)),
            folderIDs: Set(folders.map(\.id)),
            folderIDsWithFeeds: Set(feeds.compactMap { $0.folder?.id })
        )
    }

    @MainActor
    static func foldersWithFeeds(folders: [Folder], feeds: [RSSFeed]) -> [Folder] {
        folders.filter { folder in
            feeds.contains { $0.folder?.id == folder.id }
        }
    }

    @MainActor
    func displayName(
        feeds: [RSSFeed],
        folders: [Folder],
        fallback: String = String(localized: "Alle Feeds")
    ) -> String {
        switch self {
        case .all:
            return fallback
        case .feed(let id):
            return feeds.first(where: { $0.id == id })?.title ?? fallback
        case .folder(let id):
            return folders.first(where: { $0.id == id })?.name ?? fallback
        }
    }
}
