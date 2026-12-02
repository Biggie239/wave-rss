import Foundation
import SwiftData

/// In-memory sort for article lists whose `@Query` is newest-first
/// (`ArticleListView`, folder „Alle“). Home pagination uses
/// `ArticleSortOrder.sortDescriptors` instead.
enum ArticleListInMemoryOrdering {
    static func sorted(_ articles: [Article], by order: ArticleSortOrder) -> [Article] {
        switch order {
        case .newest:
            return articles
        case .oldest:
            return articles.reversed()
        case .title:
            return articles.sorted {
                $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        }
    }
}

extension FetchDescriptor<Article> {
    /// The articles of the given feeds, newest first and without bodies:
    /// a folder can hold thousands, each with a body of up to 100 KB.
    static func folderList(feedIDs: some Sequence<UUID>) -> Self {
        // Optional like `Article.feedID`, so the store can compare directly.
        let feedIDs: [UUID?] = feedIDs.map(Optional.some)
        var descriptor = Self(
            predicate: #Predicate { feedIDs.contains($0.feedID) },
            sortBy: [SortDescriptor(\.publishedAt, order: .reverse)]
        )
        descriptor.limitToListProperties()
        return descriptor
    }

    /// Leaves the article body out of a list fetch; it loads when the reader
    /// asks. Only for long lists: on a short one each row then fetches
    /// separately, which measurably hitches while scrolling (B-060).
    mutating func limitToListProperties() {
        propertiesToFetch = [
            \.id, \.guid, \.title, \.author, \.publishedAt, \.url, \.summary,
            \.imageURL, \.isRead, \.isStarred, \.isReadLater, \.isDownloaded,
            \.estimatedReadingMinutes, \.feedID
        ]
    }
}
