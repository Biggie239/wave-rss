import SwiftData
import SwiftUI

/// Shared feed removal used by Feeds tab, Manage Feeds, and legacy FeedList.
/// Always route article cleanup through `UnreadCountService` so feed badges stay consistent.
enum FeedDeletion {
    /// Deletes the feed together with its articles and local counter.
    ///
    /// If the feed's articles cannot be fetched, the feed stays: deleting it
    /// anyway would leave orphaned articles behind (B-076). Any failure is
    /// logged and shown in the acting window (`center`). Returns whether the
    /// feed is gone.
    @MainActor
    @discardableResult
    static func delete(
        _ feed: RSSFeed,
        in modelContext: ModelContext,
        center: SaveFailureCenter?
    ) -> Bool {
        let feedID = feed.id
        let descriptor = FetchDescriptor<Article>(
            predicate: #Predicate<Article> { $0.feedID == feedID }
        )
        // Nothing has changed yet if this fails, so the context is left as
        // it is: a rollback would also drop unrelated unsaved changes.
        let articlesRemoved = SaveReporting.perform(.userAction, "delete feed articles", center: center) {
            let feedArticles = try modelContext.fetch(descriptor)
            _ = try UnreadCountService(modelContext: modelContext).deleteArticlesBatch(feedArticles, save: false)
        }
        guard articlesRemoved else { return false }
        FeedLocalUnread.delete(for: feedID, in: modelContext)
        modelContext.delete(feed)
        return SaveReporting.perform(.userAction, "delete feed", center: center) {
            try modelContext.save()
        }
    }
}

extension View {
    /// Confirmation card before permanently removing a feed and its articles.
    func feedDeleteConfirmation(
        isPresented: Binding<Bool>,
        feed: RSSFeed?,
        onConfirm: @escaping (RSSFeed) -> Void
    ) -> some View {
        alert("Feed löschen?", isPresented: isPresented, presenting: feed) { target in
            Button("Abbrechen", role: .cancel) { }
            Button("Löschen", role: .destructive) {
                onConfirm(target)
            }
        } message: { target in
            Text("Möchtest du '\(target.title)' wirklich löschen? Alle Artikel dieses Feeds werden ebenfalls gelöscht.")
        }
    }
}
